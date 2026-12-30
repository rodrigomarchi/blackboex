defmodule Blackboex.HistoryTest do
  use Blackboex.DataCase, async: true
  use Oban.Testing, repo: Blackboex.Repo

  @moduletag :unit

  alias Blackboex.AgentConversations.{AgentConversation, AgentRun}
  alias Blackboex.Apis.InvocationLog
  alias Blackboex.Files
  alias Blackboex.FlowExecutions.FlowExecution
  alias Blackboex.FlowExecutions.NodeExecution
  alias Blackboex.History
  alias Blackboex.Projects
  alias Blackboex.Testing.TestRequest
  alias Blackboex.Workers.HistoryWorker

  setup do
    {user, org} = user_and_org_fixture()
    project = project_fixture(%{user: user, org: org})
    %{user: user, org: org, project: project}
  end

  defp days_ago(days), do: DateTime.add(DateTime.utc_now(), -days, :day)

  defp execution(ctx, days, attrs \\ %{}) do
    flow = ctx[:flow] || flow_fixture(Map.take(ctx, [:user, :org, :project]))
    execution = flow_execution_fixture(%{flow: flow})

    changes = Map.merge(%{status: "completed", inserted_at: days_ago(days)}, attrs)
    execution |> Ecto.Changeset.change(changes) |> Repo.update!()
  end

  defp exists?(%schema{id: id}), do: Repo.get(schema, id) != nil

  describe "prune/0" do
    test "deletes the executions older than what the project keeps, with their steps", ctx do
      old = execution(ctx, 91)
      failed = execution(ctx, 200, %{status: "failed"})
      node = node_execution_fixture(%{flow_execution: old})
      recent = execution(ctx, 89)

      assert :ok = perform_job(HistoryWorker, %{})

      refute exists?(old)
      refute exists?(failed)
      refute Repo.get(NodeExecution, node.id)
      assert exists?(recent)
    end

    test "the files of what it deletes go too", ctx do
      [free, used] = for _ <- 1..2, do: age_file(file_fixture(%{project: ctx.project}), 200)
      :ok = Files.use_in_execution(execution(ctx, 91).id, Files.reference(free))
      :ok = Files.use_in_execution(execution(ctx, 10).id, Files.reference(used))

      assert :ok = perform_job(HistoryWorker, %{})
      refute exists?(free)
      assert exists?(used)
    end

    test "never deletes one that still runs or waits", ctx do
      kept = for status <- ~w(pending running halted), do: execution(ctx, 400, %{status: status})
      History.prune()
      assert Enum.all?(kept, &exists?/1)
    end

    test "counts from the end: one that waited for long is still recent", ctx do
      waited = execution(ctx, 400, %{finished_at: days_ago(1)})
      History.prune()
      assert exists?(waited)
    end

    test "a sub-flow goes together with the execution that started it", ctx do
      parent = execution(ctx, 100, %{finished_at: days_ago(1)})
      child = execution(ctx, 100, %{parent_execution_id: parent.id, parent_node_id: "n1"})

      History.prune()
      assert exists?(child)

      parent |> Ecto.Changeset.change(finished_at: days_ago(100)) |> Repo.update!()
      History.prune()
      refute exists?(parent)
      refute exists?(child)
    end

    test "deletes old calls of APIs, requests of the Run tab and runs of the agents", ctx do
      api = api_fixture(Map.take(ctx, [:user, :org, :project]))
      old_call = invocation_log_fixture(%{api_id: api.id, inserted_at: days_ago(91)})
      call = invocation_log_fixture(%{api_id: api.id, inserted_at: days_ago(1)})

      request = fn days ->
        Repo.insert!(%TestRequest{
          api_id: api.id,
          method: "GET",
          path: "/x",
          inserted_at: days_ago(days)
        })
      end

      [old_request, recent_request] = [request.(91), request.(1)]
      [old_run, recent_run] = [agent_run(ctx, api, 91), agent_run(ctx, api, 1)]

      History.prune()

      refute Repo.get(InvocationLog, old_call.id)
      assert Repo.get(InvocationLog, call.id)
      refute exists?(old_request)
      assert exists?(recent_request)
      refute exists?(old_run)
      assert exists?(recent_run)
    end

    test "keeps the runs of an agent that wait for a person", ctx do
      api = api_fixture(Map.take(ctx, [:user, :org, :project]))
      proposed = agent_run(ctx, api, 400)
      planned = agent_run(ctx, api, 400)
      running = agent_run(ctx, api, 400, :running)

      {:ok, proposal} =
        Blackboex.ArtifactProposals.create_proposal(api, %{
          run_id: proposed.id,
          created_by_id: ctx.user.id,
          summary: "A change",
          payload: %{files: [%{path: "/src/handler.ex", content: "def handle(_), do: 1"}]}
        })

      plan = plan_fixture(%{subject: %{type: :api, id: api.id, project_id: api.project_id}})
      {:ok, _plan} = Blackboex.Plans.attach_run(plan, planned.id)

      History.prune()
      assert Enum.all?([proposed, planned, running], &exists?/1)

      proposal |> Ecto.Changeset.change(status: "rejected") |> Repo.update!()
      History.prune()
      refute exists?(proposed)
    end

    test "each project chooses for how long, or keeps everything", ctx do
      forever = project_fixture(Map.take(ctx, [:user, :org]))
      {:ok, _project} = Projects.update_project(ctx.project, %{history_days: 30})
      {:ok, _project} = Projects.update_project(forever, %{history_days: nil})

      gone = execution(ctx, 31)
      kept = execution(%{ctx | project: forever}, 4000)

      History.prune()
      refute exists?(gone)
      assert exists?(kept)
    end

    test "deletes everything that is old, however much it is", ctx do
      flow = flow_fixture(Map.take(ctx, [:user, :org, :project]))
      for _n <- 1..5, do: execution(Map.put(ctx, :flow, flow), 100)

      History.prune(2)
      assert Repo.aggregate(where(FlowExecution, flow_id: ^flow.id), :count) == 0
    end
  end

  describe "usage/1 and count_older/2" do
    test "say what a project has, and what a choice deletes", ctx do
      execution(ctx, 100)
      execution(ctx, 40)
      execution(ctx, 100, %{status: "halted"})
      other = project_fixture(Map.take(ctx, [:user, :org]))
      execution(%{ctx | project: other}, 100)

      assert %{flow_executions: 3, invocation_logs: 0, agent_runs: 0, test_requests: 0} =
               History.usage(ctx.project.id)

      assert History.count_older(ctx.project.id, 90) == 1
      assert History.count_older(ctx.project.id, 30) == 2
      assert History.count_older(ctx.project.id, nil) == 0
    end
  end

  describe "the choice of a project" do
    test "is 90 days at first, and one of the options", ctx do
      assert ctx.project.history_days == 90
      assert {:error, changeset} = Projects.update_project(ctx.project, %{history_days: 7})
      assert %{history_days: ["is invalid"]} = errors_on(changeset)
    end

    test "the project of examples keeps everything", %{user: user} do
      {:ok, %{project: project}} =
        Blackboex.Organizations.create_organization(user, %{name: "Examples keep"})

      assert project.sample_workspace
      assert project.history_days == nil
    end
  end

  defp agent_run(ctx, api, days, status \\ :completed) do
    conversation =
      Repo.get_by(AgentConversation, api_id: api.id) || agent_conversation_fixture(%{api: api})

    %{user: ctx.user, conversation: conversation, status: status}
    |> agent_run_fixture()
    |> Ecto.Changeset.change(inserted_at: days_ago(days), completed_at: days_ago(days))
    |> Repo.update!()
    |> then(&Repo.get!(AgentRun, &1.id))
  end
end
