defmodule Blackboex.Samples.WorkspaceTest do
  use Blackboex.DataCase, async: false

  use Oban.Testing, repo: Blackboex.Repo

  alias Blackboex.Apis
  alias Blackboex.Approvals
  alias Blackboex.Files
  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutor
  alias Blackboex.Flows
  alias Blackboex.Flows.Flow
  alias Blackboex.FlowSchedules
  alias Blackboex.Interfaces
  alias Blackboex.Knowledge
  alias Blackboex.Pages
  alias Blackboex.Playgrounds
  alias Blackboex.Projects
  alias Blackboex.Quality
  alias Blackboex.Repo
  alias Blackboex.Samples
  alias Blackboex.Samples.Manifest
  alias Blackboex.Tables
  alias Blackboex.Workers.FlowExecutionWorker
  alias Blackboex.Workers.KnowledgeWorker
  alias Blackboex.Workers.SamplesSyncWorker

  # A form or a chat has a flow too
  defp count(kinds),
    do: kinds |> Enum.flat_map(&Manifest.list_by_kind/1) |> length()

  # Without the ones that another sample needs and brings
  defp sample_flows(project),
    do: project.id |> Flows.list_for_project() |> Enum.filter(& &1.sample_uuid)

  defp pages(project), do: project.id |> Pages.list_page_tree() |> flatten()
  defp flatten(tree), do: Enum.flat_map(tree, &[&1.page | flatten(&1.children)])

  defp flow_named(project, name),
    do: Enum.find(Flows.list_for_project(project.id), &(&1.name == name))

  describe "provision_for_org/2" do
    test "creates the managed Examples project and all manifest samples" do
      user = user_fixture()
      org = org_fixture(%{user: user, materialize_samples: true})

      # org_fixture already provisions the sample workspace through Organizations.
      project = Projects.get_default_project(org.id)

      assert project.name == "Examples"
      assert project.sample_workspace == true
      assert project.sample_manifest_version == Manifest.version()
      assert project.sample_synced_at

      assert length(Apis.list_for_project(project.id)) == length(Manifest.list_by_kind(:api))

      assert length(sample_flows(project)) ==
               count([:flow, :form, :chat])

      assert length(pages(project)) == length(Manifest.list_by_kind(:page))

      assert length(Playgrounds.list_for_project(project.id)) ==
               length(Manifest.list_by_kind(:playground))
    end

    test "creates compiled APIs and active flows with sample UUIDs" do
      user = user_fixture()
      org = org_fixture(%{user: user, materialize_samples: true})
      project = Projects.get_default_project(org.id)

      assert Enum.all?(Apis.list_for_project(project.id), fn api ->
               api.status == "compiled" and is_binary(api.sample_uuid)
             end)

      assert flow_named(project, "Payment Validator")

      assert Enum.any?(
               sample_flows(project),
               &(&1.name == "Echo Transform" and &1.status == "active")
             )
    end

    test "preserves page hierarchy and renders flow tokens in playgrounds" do
      user = user_fixture()
      org = org_fixture(%{user: user, materialize_samples: true})
      project = Projects.get_default_project(org.id)

      pages = pages(project)
      child = Enum.find(pages, &(&1.title == "Every step of a flow"))
      parent = Enum.find(pages, &(&1.title == "Flows"))

      assert child.parent_id == parent.id

      playground =
        Enum.find(
          Playgrounds.list_for_project(project.id),
          &(&1.name =~ "Calling a Project Flow")
        )

      refute playground.code =~ "{{flow:"
      refute playground.code =~ "FLOW_TOKEN_NOT_FOUND"
    end
  end

  describe "what already happened in the project" do
    setup do
      org = org_fixture(%{user: user_fixture(), materialize_samples: true})
      %{project: Projects.get_default_project(org.id)}
    end

    test "every form, chat and table is there, and the tables have rows", %{project: project} do
      for kind <- ["form", "chat"] do
        assert length(Interfaces.list(project.id, kind)) == length(Interfaces.starters(kind))
      end

      for job <- all_enqueued(worker: FlowExecutionWorker), do: run(job)
      tables = Tables.list(project.id)
      counts = Tables.row_counts(project.id)
      assert length(tables) == 9
      for table <- tables, do: assert(counts[table.id] > 0, table.name)
    end

    test "a request waits for a decision, and a run failed and started the alert",
         %{project: project} do
      for job <- all_enqueued(worker: FlowExecutionWorker), do: run(job)

      pending = Approvals.list_pending(project.id)

      assert ["Purchase: Two monitors", "Quote: New website"] ==
               pending |> Enum.map(& &1.title) |> Enum.sort()

      # One of them has a page for the customer
      assert [%{title: "Quote: New website"}] = Enum.filter(pending, & &1.token)

      failed = flow_named(project, "Advanced Features")

      assert [%{status: "failed", error: error}] =
               FlowExecutions.list_executions_for_flow(failed.id)

      assert error =~ "email required"

      for job <- all_enqueued(worker: FlowExecutionWorker), do: run(job)
      alert = flow_named(project, "Failure Alert")

      assert [%{status: "completed", output: output}] =
               FlowExecutions.list_executions_for_flow(alert.id)

      assert inspect(output) =~ "Advanced Features failed in Validation Failed"
    end

    test "there are files: one that a row has, and one to try a flow with", %{project: project} do
      files = Map.new(Files.list(project.id), &{&1.name, &1})
      assert %{"taxi-receipt.png" => receipt, "invoice.pdf" => invoice} = files
      assert [%{table: %{name: "Expenses"}}] = Files.uses(receipt).rows
      assert invoice.kept
      assert {:ok, "%PDF" <> _rest} = Files.read(invoice)

      reader = flow_named(project, "Invoice Reader")

      assert {:ok, _execution} =
               FlowExecutor.execute_async(reader, %{"invoice" => Files.reference(invoice)})
    end

    test "there are documents: texts and a file, which the search finds", %{project: project} do
      for job <- all_enqueued(worker: KnowledgeWorker), do: perform_job(KnowledgeWorker, job.args)

      assert [%{name: "Help for customers"} = help, %{name: "Rules of the team"}] =
               Knowledge.list(project.id)

      assert Knowledge.counts(project.id) |> Map.values() == [%{"ready" => 3}, %{"ready" => 3}]

      assert [%{piece: piece} | _] =
               Knowledge.search(help, "What does the warranty not cover?", 3)

      assert piece.document.name == "warranty.pdf"
    end

    test "two flows have tests of quality, and one of them ran", %{project: project} do
      flow = flow_named(project, "Lead Scoring")
      assert [%{passed: 0, total: 3, status: :running}] = Quality.list_runs(flow)
      Oban.drain_queue(queue: :quality)

      assert [%{passed: 2, status: :completed} = run] = Quality.list_runs(flow)
      %{results: results} = Quality.load_results(run)
      assert [:passed, :passed, :failed] = Enum.map(results, & &1.status)

      support = flow_named(project, "Support Assistant")
      assert [_late_order, _invoice] = Quality.list_cases(support)
      assert Quality.list_runs(support) == []
    end

    test "there is a schedule, and it is paused", %{project: project} do
      assert [%{enabled: false}] = FlowSchedules.list_for_project(project.id)
    end

    test "a sync does not repeat any of it", %{project: project} do
      rows = Tables.row_counts(project.id)
      jobs = length(all_enqueued(worker: FlowExecutionWorker))

      assert {:ok, _} = Samples.sync_workspace(project)

      assert Tables.row_counts(project.id) == rows
      assert length(all_enqueued(worker: FlowExecutionWorker)) == jobs
      assert length(FlowSchedules.list_for_project(project.id)) == 1
    end

    defp run(job), do: FlowExecutionWorker.perform(%{job | args: job.args})
  end

  describe "sync_outdated/0" do
    setup do
      org = org_fixture(%{user: user_fixture(), materialize_samples: true})
      project = Projects.get_default_project(org.id)
      project = project |> Ecto.Changeset.change(sample_manifest_version: "old") |> Repo.update!()
      %{project: project}
    end

    test "brings the new version when the server starts", %{project: project} do
      [%{page: page} | _] = Samples.guide(project.id)
      {:ok, _page} = Pages.update_page(page, %{content: "old"})

      assert :ok = perform_job(SamplesSyncWorker, %{})

      assert Repo.reload!(project).sample_manifest_version == Manifest.version()
      assert Repo.reload!(page).content != "old"
    end

    test "leaves alone the examples that a person changed", %{project: project} do
      flow = flow_named(project, "Hello World")
      other = flow_named(project, "Order Processor")
      [playground | _] = Playgrounds.list_for_project(project.id)
      [api | _] = Apis.list_for_project(project.id)
      [file | _] = Apis.list_files(api.id)

      {:ok, _} = Flows.update_flow(flow, %{description: "mine"})
      {:ok, _} = Playgrounds.update_playground(playground, %{code: "1 + 1"})
      {:ok, _} = Apis.update_file_content(file, "# mine", %{})

      # An example of an older version, that nobody changed
      Repo.query!("UPDATE flows SET description = 'old' WHERE id = $1", [
        Ecto.UUID.dump!(other.id)
      ])

      assert :ok = Samples.sync_outdated()

      assert Repo.reload!(flow).description == "mine"
      assert Repo.reload!(playground).code == "1 + 1"
      assert Repo.reload!(file).content == "# mine"
      assert Repo.reload!(other).description == other.description
    end

    test "does nothing for a workspace of this version", %{project: project} do
      assert :ok = Samples.sync_outdated()
      synced_at = Repo.reload!(project).sample_synced_at
      assert :ok = Samples.sync_outdated()
      assert Repo.reload!(project).sample_synced_at == synced_at
    end
  end

  describe "sync_workspace/1" do
    test "is idempotent and does not duplicate samples" do
      user = user_fixture()
      org = org_fixture(%{user: user, materialize_samples: true})
      project = Projects.get_default_project(org.id)

      assert {:ok, _} = Samples.sync_workspace(project)
      assert {:ok, _} = Samples.sync_workspace(Repo.reload!(project))

      assert length(Apis.list_for_project(project.id)) == length(Manifest.list_by_kind(:api))

      assert length(sample_flows(project)) ==
               count([:flow, :form, :chat])

      assert length(pages(project)) == length(Manifest.list_by_kind(:page))

      assert length(Playgrounds.list_for_project(project.id)) ==
               length(Manifest.list_by_kind(:playground))
    end

    test "overwrites managed samples but leaves non-sample resources untouched" do
      user = user_fixture()
      org = org_fixture(%{user: user, materialize_samples: true})
      project = Projects.get_default_project(org.id)

      sample_page =
        project |> pages() |> Enum.find(& &1.sample_uuid)

      {:ok, _} = Pages.update_page(sample_page, %{content: "changed by user"})
      untouched = page_fixture(%{user: user, org: org, project: project, title: "User note"})

      assert {:ok, _} = Samples.sync_workspace(project)

      assert Repo.reload!(sample_page).content != "changed by user"
      assert Repo.reload!(untouched).title == "User note"
    end

    test "returns an error for regular projects" do
      user = user_fixture()
      org = org_fixture(%{user: user, materialize_samples: true})
      {:ok, %{project: project}} = Projects.create_project(org, user, %{name: "Regular"})

      assert {:error, {:not_sample_workspace, project_id}} =
               Samples.sync_workspace(project)

      assert project_id == project.id
    end
  end

  test "a flow of a person can have the address of a sample" do
    org = org_fixture(%{user: user_fixture(), materialize_samples: true})
    project = Projects.get_default_project(org.id)
    sample = Repo.get_by!(Flow, project_id: project.id, slug: "notification-sub-flow")
    Repo.delete!(sample)
    mine = flow_fixture(%{org: org, project: project, slug: sample.slug})

    assert {:ok, _result} = Samples.sync_workspace(project)
    again = Repo.get_by!(Flow, project_id: project.id, sample_uuid: sample.sample_uuid)
    assert again.slug != sample.slug
    assert Repo.reload!(mine).slug == sample.slug
  end

  test "a project that somebody deleted meanwhile is not a problem" do
    org = org_fixture(%{user: user_fixture(), materialize_samples: true})
    project = Projects.get_default_project(org.id)
    Repo.delete!(project)
    assert {:error, :deleted} = Samples.sync_workspace(project)
  end

  describe "sync_all_workspaces/1" do
    test "syncs sample projects and ignores regular projects" do
      user = user_fixture()
      org = org_fixture(%{user: user, materialize_samples: true})
      sample_project = Projects.get_default_project(org.id)
      {:ok, %{project: regular_project}} = Projects.create_project(org, user, %{name: "Regular"})

      assert [result] = Samples.sync_all_workspaces(project_id: sample_project.id)
      assert result.project.id == sample_project.id

      assert Samples.dry_run(project_id: regular_project.id).projects == 0
    end

    test "does not recreate a deleted sample project" do
      user = user_fixture()
      org = org_fixture(%{user: user, materialize_samples: true})
      project = Projects.get_default_project(org.id)

      assert {:ok, _} = Projects.delete_project(project)
      assert [] = Samples.sync_all_workspaces(org_id: org.id)
      assert [] = Projects.list_user_projects(org.id, user.id)
    end
  end
end
