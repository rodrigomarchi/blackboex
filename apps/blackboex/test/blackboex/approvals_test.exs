defmodule Blackboex.ApprovalsTest do
  use Blackboex.DataCase, async: true
  use Oban.Testing, repo: Blackboex.Repo

  @moduletag :integration

  alias Blackboex.Approvals
  alias Blackboex.Approvals.Approval
  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutor
  alias Blackboex.Flows.References
  alias Blackboex.Samples.FlowTemplates.Builder
  alias Blackboex.Workers.FlowExecutionWorker

  setup [:create_user_and_org]

  defp run_jobs(id), do: perform_job(FlowExecutionWorker, %{execution_id: id})
  defp execution(approval), do: FlowExecutions.get_execution(approval.flow_execution_id)

  # start → approval → end (approved) or end (not approved)
  defp two_paths(data \\ %{}) do
    %{
      "version" => "1.0",
      "nodes" => [
        Builder.node("n1", "start", {0, 0}, %{}),
        Builder.node("n2", "approval", {1, 0}, data),
        Builder.node("n3", "elixir_code", {2, 0}, %{"code" => ~s({"yes", state})}),
        Builder.node("n4", "elixir_code", {2, 1}, %{"code" => ~s({"no", state})}),
        Builder.node("n5", "end", {3, 0}, %{}),
        Builder.node("n6", "end", {3, 1}, %{})
      ],
      "edges" =>
        for {{source, port, target}, index} <-
              Enum.with_index([
                {"n1", 0, "n2"},
                {"n2", 0, "n3"},
                {"n2", 1, "n4"},
                {"n3", 0, "n5"},
                {"n4", 0, "n6"}
              ]) do
          %{
            "id" => "e#{index}",
            "source" => source,
            "source_port" => port,
            "target" => target,
            "target_port" => 0
          }
        end
    }
  end

  defp ask(ctx, data \\ %{}, input \\ %{}) do
    {:ok, %{halted: true, execution_id: id}} =
      %{user: ctx.user, org: ctx.org}
      |> flow_fixture()
      |> set_definition!(two_paths(data))
      |> FlowExecutor.execute_sync(input)

    [approval] =
      Approvals.list_pending(FlowExecutions.get_execution(id).project_id)
      |> Enum.filter(&(&1.flow_execution_id == id))

    approval
  end

  test "a flow stops and shows what it asks", ctx do
    data = %{"title" => "Refund {{input.name}}?", "message" => "Total: {{input.total}}"}
    approval = ask(ctx, data, %{"name" => "Ana", "total" => 90})

    assert approval.title == "Refund Ana?"
    assert approval.message == "Total: 90"
    assert approval.payload == %{"name" => "Ana", "total" => 90}
    assert approval.flow_execution.flow.organization_id == ctx.org.id
    assert length(Approvals.list_pending(approval.project_id)) == 1
    assert execution(approval).status == "halted"
  end

  test "an approved flow follows the first output", ctx do
    approval = ask(ctx)

    assert {:ok, %{status: "approved", note: "ok"} = approval} =
             Approvals.decide(approval, ctx.user, :approved, %{"note" => "ok"})

    assert approval.decided_by.id == ctx.user.id

    assert_enqueued(
      worker: FlowExecutionWorker,
      args: %{execution_id: approval.flow_execution_id}
    )

    assert :ok = run_jobs(approval.flow_execution_id)

    assert %{status: "completed", output: "yes", shared_state: state} = execution(approval)
    assert %{"status" => "approved", "note" => "ok", "decided_by" => email} = state["approval"]
    assert email == ctx.user.email
    assert Approvals.list_pending(approval.project_id) == []
    assert [%{id: id}] = Approvals.list_closed(approval.project_id)
    assert id == approval.id
  end

  test "a rejected flow follows the second output", ctx do
    approval = ask(ctx)
    assert {:ok, %{status: "rejected"}} = Approvals.decide(approval, ctx.user, :rejected)
    assert :ok = run_jobs(approval.flow_execution_id)
    assert execution(approval).output == "no"
  end

  test "only the first decision counts", ctx do
    approval = ask(ctx)
    assert {:ok, _approval} = Approvals.decide(approval, ctx.user, :approved)
    assert {:error, :already_decided} = Approvals.decide(approval, ctx.user, :rejected)
    assert Approvals.get(approval.project_id, approval.id).status == "approved"
  end

  test "nobody decides in time", ctx do
    approval = ask(ctx, %{"expires_in_hours" => 1})
    assert :ok = perform_job(FlowExecutionWorker, %{})
    assert Repo.reload!(approval).status == "pending"

    past = DateTime.add(DateTime.utc_now(), -1, :second)
    approval |> Ecto.Changeset.change(expires_at: past) |> Repo.update!()

    assert :ok = perform_job(FlowExecutionWorker, %{})
    assert Repo.reload!(approval).status == "expired"
    assert :ok = run_jobs(approval.flow_execution_id)
    assert %{output: "no", shared_state: state} = execution(approval)
    assert state["approval"]["status"] == "expired"
  end

  test "a flow that was cancelled no longer asks", ctx do
    approval = ask(ctx)
    Approvals.subscribe(approval.project_id)
    FlowExecutions.cancel(approval.flow_execution_id, "stopped")

    assert_receive :approvals_changed
    assert Repo.reload!(approval).status == "cancelled"
    assert {:error, :already_decided} = Approvals.decide(approval, ctx.user, :approved)
    assert execution(approval).status == "failed"
    assert Approvals.list_closed(approval.project_id) == []
  end

  test "a decision that arrives while the flow stops is not lost", ctx do
    approval = ask(ctx)

    # The moment between the node that asks and the flow that stops
    execution(approval) |> Ecto.Changeset.change(status: "running") |> Repo.update!()
    assert {:ok, _approval} = Approvals.decide(approval, ctx.user, :approved)
    assert FlowExecutions.halt(approval.flow_execution_id, ["n2"]) == :continue
  end

  test "the approval of a sub-flow continues the flow that called it", ctx do
    child = flow_fixture(%{user: ctx.user, org: ctx.org}) |> set_definition!(two_paths())
    call = {"sub_flow", %{"flow_id" => child.id}}

    parent =
      %{user: ctx.user, org: ctx.org}
      |> flow_fixture()
      |> set_definition!(linear_definition([call]))

    assert {:ok, %{halted: true, execution_id: id}} = FlowExecutor.execute_sync(parent, %{})
    [approval] = Approvals.list_pending(parent.project_id)
    assert {:ok, _approval} = Approvals.decide(approval, ctx.user, :approved)
    assert :ok = run_jobs(approval.flow_execution_id)
    assert_enqueued(worker: FlowExecutionWorker, args: %{execution_id: id})
    assert :ok = run_jobs(id)
    assert FlowExecutions.get_execution(id).output == "yes"
  end

  test "a project does not see the approvals of another", ctx do
    approval = approval_fixture(%{user: ctx.user, org: ctx.org, title: "Mine"})
    other = project_fixture()

    assert %Approval{title: "Mine"} = Approvals.get(approval.project_id, approval.id)
    assert Approvals.get(other.id, approval.id) == nil
    assert Approvals.get(approval.project_id, "nope") == nil
    assert Approvals.list_pending(other.id) == []
  end

  test "a note has a limit", ctx do
    approval = approval_fixture(%{user: ctx.user, org: ctx.org})
    note = String.duplicate("a", 2_001)

    assert {:error, %Ecto.Changeset{}} =
             Approvals.decide(approval, ctx.user, :approved, %{"note" => note})

    assert Repo.reload!(approval).status == "pending"
  end

  test "the approval template records who decided, or that nobody did", ctx do
    flow =
      flow_from_template_fixture(%{
        user: ctx.user,
        org: ctx.org,
        template_id: "approval_workflow"
      })

    input = %{"request" => "Laptop", "amount" => 500, "auto_approve_below" => 100}

    for {decision, note} <- [approved: "ok", rejected: "too much"] do
      {:ok, %{halted: true, execution_id: id}} = FlowExecutor.execute_sync(flow, input)
      [approval] = Approvals.list_pending(flow.project_id)
      assert approval.title == "Laptop: 500"
      {:ok, _approval} = Approvals.decide(approval, ctx.user, decision, %{"note" => note})
      assert :ok = run_jobs(id)

      assert FlowExecutions.get_execution(id).output == %{
               "decision" => to_string(decision),
               "reason" => note,
               "approved_by" => ctx.user.email
             }
    end
  end

  describe "a page for a person without an account" do
    # The flow that sends the link gives back what it received
    defp sender(ctx, code \\ "{input, state}") do
      %{user: ctx.user, org: ctx.org, name: "Send the link"}
      |> flow_fixture()
      |> set_definition!(linear_definition([{"elixir_code", %{"code" => code}}]))
    end

    defp ask_outside(ctx, data \\ %{}) do
      data = Map.merge(%{"title" => "A quote", "link_flow_id" => sender(ctx).id}, data)
      ask(ctx, data, %{"email" => "ana@example.com"})
    end

    defp sent(approval) do
      from(e in FlowExecutions.FlowExecution,
        where: e.parent_execution_id == ^approval.flow_execution_id
      )
      |> Repo.all()
    end

    test "a flow that asks for other things cannot send it", ctx do
      assert Approvals.can_send_link?(sender(ctx))

      for {name, type, can?} <- [
            {"link", "string", true},
            {"input", "object", true},
            {"email", "string", false}
          ] do
        field = %{"name" => name, "type" => type, "required" => true}
        start = %{"payload_schema" => [field]}
        flow = set_definition!(sender(ctx), linear_definition([], start: start))
        assert Approvals.can_send_link?(flow) == can?
      end
    end

    test "the flow that sends it receives the address, once", ctx do
      approval = ask_outside(ctx, %{"message" => "1200 euros"})
      url = Approvals.page_url(approval)
      assert url =~ ~r"^http.+/a/[\w-]{32}$"

      assert [%{status: "completed", output: output}] = sent(approval)

      assert %{
               "title" => "A quote",
               "message" => "1200 euros",
               "link" => ^url,
               "expires_at" => _time,
               "input" => %{"email" => "ana@example.com"}
             } = output

      # Another step of the flow, or a deploy, runs the node again
      run_jobs(approval.flow_execution_id)
      assert [_one] = sent(approval)
      assert execution(approval).status == "halted"
    end

    test "the address stops working after three days, or when the step says", ctx do
      hours = &DateTime.diff(&1.expires_at, DateTime.utc_now(), :hour)
      assert hours.(ask_outside(ctx)) in 71..72
      assert hours.(ask_outside(ctx, %{"expires_in_hours" => 5})) in 4..5
    end

    test "a visitor decides with their name, and the flow gets it", ctx do
      token = ask_outside(ctx).token
      approval = Approvals.get_by_token(token)

      assert {:error, %Ecto.Changeset{}} =
               Approvals.decide(approval, :visitor, :approved, %{"decided_by_name" => " "})

      attrs = %{"decided_by_name" => "Ana Lima", "note" => "Good price"}
      assert {:ok, decided} = Approvals.decide(approval, :visitor, :approved, attrs)
      assert Approvals.decided_by(decided) == "Ana Lima"
      assert {:error, :already_decided} = Approvals.decide(approval, :visitor, :rejected, attrs)

      run_jobs(approval.flow_execution_id)
      assert %{output: "yes", shared_state: %{"approval" => state}} = execution(approval)
      assert %{"decided_by" => "Ana Lima", "note" => "Good price"} = state

      assert [%{action: "approval.approved", detail: "Ana Lima, with the link"}] =
               Enum.filter(Blackboex.Audit.list(ctx.org.id), &(&1.action =~ "approval"))
    end

    test "nobody decides after the time, also before the server closes it", ctx do
      approval = ask_outside(ctx)
      past = DateTime.add(DateTime.utc_now(), -1, :second)
      approval = approval |> Ecto.Changeset.change(expires_at: past) |> Repo.update!()

      assert Approvals.status(approval) == "expired"
      attrs = %{"decided_by_name" => "Ana"}
      assert {:error, :already_decided} = Approvals.decide(approval, :visitor, :approved, attrs)
      assert {:error, :already_decided} = Approvals.decide(approval, ctx.user, :approved)
    end

    test "the team can decide first", ctx do
      approval = ask_outside(ctx)
      assert {:ok, _approval} = Approvals.decide(approval, ctx.user, :rejected)
      assert Approvals.get_by_token(approval.token).status == "rejected"
    end

    test "without a flow that sends it, there is no page", ctx do
      approval = ask(ctx, %{"link_flow_id" => ""})
      assert approval.token == nil
      assert Approvals.page_url(approval) == nil
      assert_raise FunctionClauseError, fn -> Approvals.decide(approval, :visitor, :approved) end
      assert Approvals.get_by_token("nothing") == nil
    end

    test "the flow fails when the address was not sent, and nobody can decide", ctx do
      for {flow_id, reason} <- [
            {sender(ctx, ~s(raise "no answer")).id, "no answer"},
            {flow_fixture().id, "not found"}
          ] do
        flow = flow_fixture(%{user: ctx.user, org: ctx.org})
        flow = set_definition!(flow, two_paths(%{"link_flow_id" => flow_id}))
        assert {:error, %{error: error, execution_id: id}} = FlowExecutor.execute_sync(flow, %{})
        assert error =~ "the link of the approval was not sent"
        assert error =~ reason
        assert %{status: "cancelled"} = Repo.get_by!(Approval, flow_execution_id: id)
      end
    end

    test "the flow that sends the link is something that the step uses", ctx do
      sender = sender(ctx)
      definition = two_paths(%{"link_flow_id" => sender.id})
      assert References.list(definition) == [{"flow", sender.id}]
      # The team can decide without it
      assert References.empty_steps(two_paths()) == []
    end
  end
end
