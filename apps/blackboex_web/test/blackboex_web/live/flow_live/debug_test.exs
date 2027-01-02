defmodule BlackboexWeb.FlowLive.DebugTest do
  @moduledoc "Finding and repairing problems in the editor: run again, test a step, versions, fix."
  use BlackboexWeb.ConnCase, async: true
  use Oban.Testing, repo: Blackboex.Repo

  import Blackboex.Samples.FlowTemplates.Builder, only: [definition: 2, edges: 1, node: 4]

  @moduletag :liveview
  @moduletag :capture_log

  alias Blackboex.AgentConversations
  alias Blackboex.Agents.Topics
  alias Blackboex.FlowAgent
  alias Blackboex.FlowExecutions
  alias Blackboex.FlowHttpStub
  alias Blackboex.Flows

  setup [:register_and_log_in_user, :create_org, :create_flow]

  setup %{org: org, project: project, flow: flow},
    do: %{path: "/orgs/#{org.slug}/projects/#{project.slug}/flows/#{flow.id}/edit"}

  defp steps(code, last \\ []) do
    linear_definition(
      [
        {"elixir_code", %{"name" => "Load", "code" => ~s|{%{"total" => 5}, %{"user" => "Ana"}}|}},
        {"elixir_code", %{"name" => "Double", "code" => code}}
      ] ++ last
    )
  end

  defp call,
    do: {"http_request", %{"name" => "Mail", "method" => "POST", "url" => "http://api.test/mail"}}

  defp ran(flow, definition),
    do: ended_execution_fixture(%{flow: flow, definition: definition, input: %{"order" => 77}})

  defp open(ctx, execution \\ nil) do
    path = if execution, do: "#{ctx.path}?execution=#{execution.id}", else: ctx.path
    {:ok, view, _html} = live(ctx.conn, path)
    view
  end

  defp click(view, selector), do: view |> element(selector) |> render_click()

  defp select(view, id, type, data),
    do: render_hook(view, "node_selected", %{"id" => id, "type" => type, "data" => data})

  describe "run again" do
    test "shows what runs and what is saved, and then the new execution", ctx do
      failed = ran(ctx.flow, steps(~s|raise "no"|, [call()]))
      view = open(ctx, failed)

      assert view |> element("[data-testid=flow-execution-error]") |> render() =~ "no"
      set_definition!(ctx.flow, steps(~s|input["total"] * 2|))

      click(view, "[data-testid=flow-run-again]")
      assert_has(view, "[data-role=step][data-node-id=n2][data-state=saved]")
      assert_has(view, "[data-role=step][data-node-id=n3][data-state=runs]")

      click(view, "[data-testid=flow-rerun-confirm]")
      wait_until(view, "[data-role=execution-source]")
      assert_has(view, "[data-role=execution-source]", String.slice(failed.id, 0, 8))
      assert_has(view, "[data-node-id=n2] [data-role=reused]")

      [again, _failed] = FlowExecutions.list_executions_for_flow(ctx.flow.id)
      assert_patch(view, "#{ctx.path}?execution=#{again.id}")
      assert again.output == 10
    end

    test "lists only the branch that the condition took", ctx do
      steps = fn last ->
        definition(
          [
            node("n1", "start", {0, 0}, %{}),
            node("n2", "condition", {0, 0}, %{"expression" => "1"}),
            node("n3", "end", {0, 0}, %{}),
            node("n4", "elixir_code", {0, 0}, %{"code" => last})
          ],
          edges([{"n1", "n2"}, {"n2", "n3"}, {"n2", 1, "n4"}])
        )
      end

      view = open(ctx, ran(ctx.flow, steps.(~s|raise "no"|)))
      click(view, "[data-testid=flow-run-again]")
      assert_has(view, "[data-testid=flow-rerun-plan] [data-node-id=n4][data-state=runs]")
      refute_has(view, "[data-testid=flow-rerun-plan] [data-node-id=n3]")

      # From the condition, any branch can run
      click(view, "[phx-click=cancel_run_again]")
      click(view, "[data-testid=flow-execution-node-row][data-node-id=n2]")
      click(view, "[data-role=run-again-from]")
      assert_has(view, "[data-testid=flow-rerun-plan] [data-node-id=n3][data-state=runs]")
    end

    test "warns about the calls that happen again, and can be cancelled", ctx do
      Req.Test.stub(FlowHttpStub, &Plug.Conn.send_resp(&1, 200, "ok"))
      done = ran(ctx.flow, steps("1", [call()]))
      view = open(ctx, done)

      click(view, "[data-node-id=n4]")
      click(view, "[data-role=run-again-from]")
      plan = view |> element("[data-testid=flow-rerun-plan]") |> render()
      assert plan =~ "Run again from Mail"
      assert plan =~ "What they do outside the flow happens again."

      click(view, "[phx-click=cancel_run_again]")
      refute_has(view, "[data-testid=flow-rerun-plan]")
    end
  end

  describe "test a step" do
    test "runs a change that is not saved with the data of an execution", ctx do
      failed = ran(ctx.flow, steps(~s|raise "no"|))
      view = open(ctx, failed)

      click(view, "[data-testid=flow-execution-node-row][data-node-id=n3]")
      click(view, "[data-role=test-step]")
      assert_patch(view, ctx.path)
      assert_push_event(view, "select_node", %{id: "n3"})

      # The canvas selects the step
      select(view, "3", "elixir_code", %{"name" => "Double", "code" => ~s|raise "no"|})
      drawer = view |> element("[data-testid=flow-step-test-drawer]") |> render()
      assert drawer =~ "Total"
      assert drawer =~ "Ana"

      fixed = ~s|input["total"] * 3|
      render_hook(view, "update_node_data", %{"field" => "code", "value" => fixed})
      click(view, "[data-testid=flow-step-test-run]")
      assert_push_event(view, "export_step_test", %{})
      render_hook(view, "test_step", %{"definition" => steps("old")})

      wait_until(view, "[data-role=step-test-result][data-status=completed]")
      assert view |> element("[data-role=step-test-result]") |> render() =~ "15"
      assert Flows.get_flow(ctx.org.id, ctx.flow.id).definition == steps(~s|raise "no"|)
    end

    test "shows the error, and what it needs when it cannot start", ctx do
      ran(ctx.flow, steps("1"))
      view = open(ctx)
      select(view, "3", "elixir_code", %{"code" => ~s|raise "wrong"|})
      click(view, "[data-testid=flow-open-step-test]")
      render_hook(view, "test_step", %{"definition" => steps("1")})
      wait_until(view, "[data-role=step-test-result][data-status=failed]")
      assert render(view) =~ "wrong"

      render_hook(view, "test_step", %{"definition" => linear_definition()})
      assert_has(view, "[data-role=step-test-problem]")
    end

    test "without an execution it says how to get data", ctx do
      set_definition!(ctx.flow, steps("1"))
      view = open(ctx)
      select(view, "3", "elixir_code", %{})
      click(view, "[data-testid=flow-open-step-test]")
      assert view |> element("[data-testid=flow-step-test-drawer]") |> render() =~ "No data yet"
      click(view, "[data-testid=flow-step-test-drawer] [phx-click=open_run_drawer]")
      assert_has(view, "[data-testid=flow-run-drawer]")
    end

    test "a step that waits for someone cannot be tested", ctx do
      view = open(ctx)
      select(view, "3", "approval", %{})
      refute_has(view, "[data-testid=flow-open-step-test]")
    end

    test "the data of another flow is not available", ctx do
      ran(ctx.flow, steps("1"))
      other = ran(flow_fixture(%{user: ctx.user, org: ctx.org}), steps("2"))
      view = open(ctx)
      select(view, "3", "elixir_code", %{})
      click(view, "[data-testid=flow-open-step-test]")
      render_hook(view, "choose_step_data", %{"source_id" => other.id})
      refute render(view) =~ String.slice(other.id, 0, 8)

      assert {:error, {:live_redirect, %{to: to}}} =
               live(ctx.conn, "#{ctx.path}?execution=#{other.id}")

      assert to == ctx.path
    end
  end

  describe "versions" do
    test "lists, compares and goes back", ctx do
      {:ok, flow} = Flows.update_definition(ctx.flow, steps("1"), %{user_id: ctx.user.id})

      {:ok, _flow} =
        Flows.update_definition(flow, steps("2"), %{origin: "ai", summary: "Use two"})

      view = open(ctx)

      click(view, "[data-testid=flow-action-versions]")
      assert view |> element("[data-role=version][data-number='2']") |> render() =~ "Use two"
      assert view |> element("[data-role=version][data-number='1']") |> render() =~ ctx.user.email

      click(view, "[data-role=version][data-number='2']")
      assert_has(view, "[data-role=changed-step][data-node-id=n3][data-change=changed]")
      assert_has(view, "[data-change=del]", "1")
      assert_has(view, "[data-change=ins]", "2")
      refute_has(view, "[data-testid=flow-version-restore]")

      click(view, "[phx-click=deselect_version]")
      click(view, "[data-role=version][data-number='1']")
      assert_has(view, "[data-role=changed-step][data-node-id=n3][data-change=added]")

      view |> element("#version-compare") |> render_change(%{"base" => "2"})
      assert_has(view, "[data-role=changed-step][data-node-id=n3][data-change=changed]")

      click(view, "[data-testid=flow-version-restore]")
      definition = steps("1")
      assert_push_event(view, "flow_chat:reload_definition", %{definition: ^definition})
      assert_has(view, "[data-role=version][data-number='3'][data-origin=restored]")
      assert Flows.get_flow(ctx.org.id, ctx.flow.id).definition == definition
    end

    test "a save in the editor is a version of the person", ctx do
      view = open(ctx)
      click(view, "[data-testid=flow-action-versions]")
      assert render(view) =~ "No versions yet"
      render_hook(view, "save_definition", %{"definition" => steps("1")})
      user_id = ctx.user.id
      assert [%{origin: "edited", created_by_id: ^user_id}] = Flows.list_versions(ctx.flow)
    end

    test "an execution says which version it used", ctx do
      done = ran(ctx.flow, steps("1"))
      set_definition!(ctx.flow, steps("2"))
      assert_has(open(ctx, done), "[data-role=execution-version]", "Version 1")
    end

    test "a proposal must be decided first", ctx do
      failed = ran(ctx.flow, steps(~s|raise "no"|))
      set_definition!(ctx.flow, steps("1"))
      fix_proposal_fixture(%{failed: failed, definition: steps("2"), user: ctx.user})
      view = open(ctx)
      click(view, "[data-testid=flow-action-versions]")
      click(view, "[data-role=version][data-number='1']")
      assert click(view, "[data-testid=flow-version-restore]") =~ "Accept or reject the proposal"
    end
  end

  describe "fix with AI" do
    test "without an AI it says how to connect one", ctx do
      view = open(ctx, ran(ctx.flow, steps(~s|raise "no"|)))
      refute_has(view, "[data-testid=flow-fix-with-ai]")
      assert_has(view, "a[href$='/integrations']", "Connect an AI")
    end

    test "is not for a flow that only lost the AI", ctx do
      llm_integration_fixture(%{project: ctx.project})
      error = Blackboex.LLM.error_message(:timeout)
      view = open(ctx, ran(ctx.flow, steps(~s|raise "#{error}"|)))

      refute_has(view, "[data-testid=flow-fix-with-ai]")
      assert_has(view, "[data-testid=flow-run-again]")
    end

    test "asks the agent, and shows the tested change when it ends", ctx do
      llm_integration_fixture(%{project: ctx.project})
      failed = ran(ctx.flow, steps(~s|raise "no"|))
      view = open(ctx, failed)

      click(view, "[data-testid=flow-fix-with-ai]")
      assert_patch(view, ctx.path)
      assert render(view) =~ "Fix the error in &quot;Double&quot;"

      assert_enqueued(
        worker: Blackboex.Agents.KickoffWorker,
        args: %{"input" => %{"failed_execution_id" => failed.id}}
      )

      # The agent ends
      fixed = steps("input")
      {:ok, _test} = FlowAgent.test_fix(failed, fixed)
      proposal = fix_proposal_fixture(%{failed: failed, definition: fixed, user: ctx.user})
      run = %{subject_type: :flow, subject_id: ctx.flow.id}
      Topics.broadcast(run, {:agent_run_started, %{run_id: proposal.run_id, run_type: :edit}})

      result = %{kind: :edit, definition: fixed, summary: "Done", proposal_id: proposal.id}
      Topics.broadcast(run, {:agent_run_completed, %{run_id: proposal.run_id, result: result}})

      wait_until(view, "[data-testid=flow-review-drawer] [data-verdict=works]")
      assert_has(view, "[data-role=fix-test-steps] [data-node-id=n3][data-state=worked]")
      assert_has(view, "[data-role=changed-step][data-node-id=n3]")
      assert_push_event(view, "highlight_changes", %{nodes: [%{id: "n3", change: :changed}]})
      assert view |> element("[data-verdict=works]") |> render() =~ "Nothing was called outside"

      # Accepting leads back to the execution, to run it again
      click(view, "[phx-click=accept_proposal]")
      assert_patch(view, "#{ctx.path}?execution=#{failed.id}")
      assert_has(view, "[data-testid=flow-run-again]")
      assert_push_event(view, "highlight_changes", %{nodes: []})
      assert Flows.get_flow(ctx.org.id, ctx.flow.id).definition == fixed
    end

    test "asks before it calls the outside", ctx do
      test_pid = self()

      Req.Test.stub(FlowHttpStub, fn conn ->
        send(test_pid, :called)
        Plug.Conn.send_resp(conn, 200, "ok")
      end)

      failed = ran(ctx.flow, steps(~s|raise "no"|, [call()]))
      fixed = steps("1", [call()])
      fix_proposal_fixture(%{failed: failed, definition: fixed, user: ctx.user})
      view = open(ctx)

      click(view, "[data-testid=flow-open-review]")
      assert_has(view, "[data-verdict=not_tested]")
      click(view, "[data-testid=flow-fix-test]")
      wait_until(view, "[data-verdict=stopped]")
      assert view |> element("[data-verdict=stopped]") |> render() =~ "Mail"
      assert_has(view, "[data-node-id=n4][data-state=stopped]")
      refute_received :called

      click(view, "[data-testid=flow-fix-allow]")
      wait_until(view, "[data-verdict=works]")
      assert_received :called
      refute view |> element("[data-verdict=works]") |> render() =~ "Nothing was called outside"
    end

    test "the examples that passed are there, and stay as tests", ctx do
      failed = ran(ctx.flow, steps(~s|raise "no"|))
      proposal = fix_proposal_fixture(%{failed: failed, definition: steps("1"), user: ctx.user})

      example = %{
        "name" => "two units",
        "input" => %{"units" => 2},
        "answers" => %{"n2" => %{"price" => 12.5}},
        "checks" => [
          %{"kind" => "equals", "field" => "total", "value" => "4"},
          %{"kind" => "has", "field" => "say", "value" => "thanks"}
        ]
      }

      proposal
      |> Ecto.Changeset.change(payload: Map.put(proposal.payload, "examples", [example]))
      |> Blackboex.Repo.update!()

      view = open(ctx)
      click(view, "[data-testid=flow-open-review]")
      shown = view |> element("[data-role=review-examples]") |> render()
      for text <- ["two units", "Load answers", "12.5", "thanks"], do: assert(shown =~ text)

      assert_has(view, "[data-role=review-examples] [data-role=check]")

      assert render_click(view, "accept_proposal") =~ "Its example is now a test in Quality."
      assert [%{name: "two units"}] = Blackboex.Quality.list_cases(ctx.flow)
    end

    test "a change of the proposal asks for a new test", ctx do
      failed = ran(ctx.flow, steps(~s|raise "no"|))
      {:ok, _test} = FlowAgent.test_fix(failed, steps("1"))
      proposal = fix_proposal_fixture(%{failed: failed, definition: steps("1"), user: ctx.user})

      proposal.run_id
      |> AgentConversations.get_run!()
      |> Ecto.Changeset.change(run_summary: "Done.\n\n- No taxes")
      |> Blackboex.Repo.update!()

      view = open(ctx)
      click(view, "[data-testid=flow-open-review]")
      assert_has(view, "[data-verdict=works]")
      # What the AI said and decided is there, as Markdown
      assert_has(view, "[data-role=proposal-explanation] li")

      render_hook(view, "save_definition", %{"definition" => steps("2")})
      assert_has(view, "[data-verdict=not_tested]")
    end
  end

  test "who can only see the project cannot do any of it", ctx do
    failed = ran(ctx.flow, steps(~s|raise "no"|))
    member = user_fixture()
    org_member_fixture(%{org: ctx.org, user: member, role: :member})
    project_membership_fixture(%{project: ctx.project, user: member, role: :viewer})
    conn = log_in_user(build_conn(), member)

    case live(conn, "#{ctx.path}?execution=#{failed.id}") do
      {:ok, view, _html} ->
        render_click(view, "plan_run_again")

        for event <- ~w(run_again fix_with_ai test_fix allow_call),
            do: render_click(view, event)

        render_hook(view, "restore_version", %{"number" => "1"})

      _refused ->
        :ok
    end

    assert length(FlowExecutions.list_executions_for_flow(ctx.flow.id)) == 1
    assert length(Flows.list_versions(ctx.flow)) == 1
    refute_enqueued(worker: Blackboex.Agents.KickoffWorker)
  end
end
