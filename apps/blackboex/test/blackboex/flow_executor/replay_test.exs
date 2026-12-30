defmodule Blackboex.FlowExecutor.ReplayTest do
  @moduledoc "Running again, testing one node and testing a fix, from an execution that ended."
  use Blackboex.DataCase, async: true

  import Blackboex.Samples.FlowTemplates.Builder, only: [definition: 2, edges: 1, node: 4]

  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutor
  alias Blackboex.FlowHttpStub
  alias Blackboex.Flows

  @moduletag :integration

  setup [:create_user_and_org, :create_flow]

  defp code(code, data \\ %{}), do: {"elixir_code", Map.put(data, "code", code)}

  defp http(path, data \\ %{}) do
    {"http_request",
     Map.merge(
       %{"method" => "POST", "url" => "http://api.test/#{path}", "max_retries" => 0},
       data
     )}
  end

  defp run(flow, definition, input \\ %{}),
    do: ended_execution_fixture(%{flow: flow, definition: definition, input: input})

  defp execute({:ok, execution}) do
    outcome = FlowExecutor.execute(execution.id)
    {outcome, FlowExecutions.get_execution(execution.id)}
  end

  defp stub_http(answers \\ %{}) do
    test_pid = self()

    Req.Test.stub(FlowHttpStub, fn conn ->
      send(test_pid, {:request, conn.request_path})
      {status, body} = Map.get(answers, conn.request_path, {200, "ok"})
      Plug.Conn.send_resp(conn, status, body)
    end)
  end

  defp requests(acc \\ []) do
    receive do
      {:request, path} -> requests([path | acc])
    after
      0 -> Enum.reverse(acc)
    end
  end

  defp nodes(execution), do: Map.new(execution.node_executions, &{&1.node_id, &1})

  describe "run_again/2" do
    test "continues a failure after the flow is fixed, without repeating what worked", ctx do
      stub_http()

      failed =
        run(ctx.flow, linear_definition([http("charge"), code(~s|raise "no"|)]), %{"a" => 1})

      assert failed.status == "failed"
      assert requests() == ["/charge"]

      set_definition!(ctx.flow, linear_definition([http("charge"), code(~s|input["status"]|)]))
      assert FlowExecutor.reused_nodes(failed) == ["n1", "n2"]

      assert {{:ok, %{output: 200}}, again} = failed |> FlowExecutor.run_again() |> execute()
      assert requests() == []
      assert again.source_execution_id == failed.id
      assert again.input == %{"a" => 1}

      assert %{"n1" => %{reused: true}, "n2" => %{reused: true}, "n3" => %{reused: false}} =
               nodes(again)
    end

    test "runs again everything after a node that changed", %{flow: flow} do
      steps = &linear_definition([code(&1), code("input + 1"), code("input + 1")])
      done = run(flow, steps.("1"))
      set_definition!(flow, steps.("10"))

      assert FlowExecutor.reused_nodes(done, "n4") == ["n1"]
      assert {{:ok, %{output: 12}}, _again} = done |> FlowExecutor.run_again("n4") |> execute()
    end

    test "a name or a place on the canvas is not a change", %{flow: flow} do
      definition = linear_definition([code("1"), code("2")])
      done = run(flow, definition)

      definition
      |> put_in(["nodes", Access.at(1), "data", "name"], "Another")
      |> put_in(["nodes", Access.at(1), "position", "x"], 999)
      |> then(&set_definition!(flow, &1))

      assert FlowExecutor.reused_nodes(done, "n3") == ["n1", "n2"]
    end

    test "an execution that completed starts from the beginning", %{flow: flow} do
      done = run(flow, linear_definition([code("1")]))
      assert FlowExecutor.reused_nodes(done) == []
      assert {{:ok, _}, again} = done |> FlowExecutor.run_again() |> execute()
      refute Enum.any?(again.node_executions, & &1.reused)
    end

    test "a node that the failure undid runs again, with what comes after it", ctx do
      stub_http()
      undo = %{"undo_config" => %{"method" => "POST", "url" => "http://api.test/refund"}}
      steps = &linear_definition([http("charge", undo), http("mail"), code(&1)])
      failed = run(ctx.flow, steps.(~s|raise "no"|))
      assert requests() == ["/charge", "/mail", "/refund"]

      set_definition!(ctx.flow, steps.("1"))
      assert FlowExecutor.reused_nodes(failed) == ["n1"]
      failed |> FlowExecutor.run_again() |> execute()
      assert requests() == ["/charge", "/mail"]
    end

    test "a second failure does not undo what the first execution did", %{flow: flow} do
      stub_http()
      undo = %{"undo_config" => %{"method" => "POST", "url" => "http://api.test/refund"}}
      done = run(flow, linear_definition([http("charge", undo), code("1")]))
      set_definition!(flow, linear_definition([http("charge", undo), code(~s|raise "no"|)]))

      assert {{:error, _}, again} = done |> FlowExecutor.run_again("n3") |> execute()
      assert nodes(again)["n2"].reused
      assert requests() == ["/charge"]
    end

    test "keeps the branch that a condition took", %{flow: flow} do
      steps = fn last ->
        definition(
          [
            node("n1", "start", {0, 0}, %{}),
            node("n2", "condition", {0, 0}, %{"expression" => "1"}),
            node("n3", "end", {0, 0}, %{}),
            node("n4", "elixir_code", {0, 0}, %{"code" => last}),
            node("n5", "end", {0, 0}, %{})
          ],
          edges([{"n1", "n2"}, {"n2", "n3"}, {"n2", 1, "n4"}, {"n4", "n5"}])
        )
      end

      failed = run(flow, steps.(~s|raise "no"|))
      set_definition!(flow, steps.(~s|"yes"|))

      assert {{:ok, %{output: "yes"}}, again} = failed |> FlowExecutor.run_again() |> execute()
      assert %{"n2" => %{reused: true}, "n3" => %{status: "skipped"}} = nodes(again)
    end

    test "the branch that worked is used again, and the step where they join runs", ctx do
      stub_http()

      steps = fn code ->
        definition(
          [
            node("n1", "start", {0, 0}, %{}),
            node("n2", "http_request", {0, 0}, elem(http("charge"), 1)),
            node("n3", "elixir_code", {0, 0}, %{"code" => code}),
            node("n4", "elixir_code", {0, 0}, %{"code" => "input |> Map.keys() |> Enum.sort()"}),
            node("n5", "end", {0, 0}, %{})
          ],
          edges([{"n1", "n2"}, {"n1", "n3"}, {"n2", "n4"}, {"n3", "n4"}, {"n4", "n5"}])
        )
      end

      failed = run(ctx.flow, steps.(~s|:timer.sleep(200); raise "no"|))
      set_definition!(ctx.flow, steps.("1"))

      assert {{:ok, %{output: ["n2", "n3"]}}, again} =
               failed |> FlowExecutor.run_again() |> execute()

      assert %{"n2" => %{reused: true}, "n3" => %{reused: false}} = nodes(again)
      assert requests() == ["/charge"]
    end

    test "what comes after a decision is used again too", %{flow: flow} do
      steps = fn last ->
        definition(
          [
            node("n1", "start", {0, 0}, %{}),
            node("n2", "condition", {0, 0}, %{"expression" => "1"}),
            node("n3", "elixir_code", {0, 0}, %{"code" => "3"}),
            node("n4", "elixir_code", {0, 0}, %{"code" => "input"}),
            node("n5", "elixir_code", {0, 0}, %{"code" => last}),
            node("n6", "end", {0, 0}, %{})
          ],
          edges([
            {"n1", "n2"},
            {"n2", "n3"},
            {"n3", "n4"},
            {"n2", 1, "n4"},
            {"n4", "n5"},
            {"n5", "n6"}
          ])
        )
      end

      failed = run(flow, steps.(~s|raise "no"|))
      assert FlowExecutor.reused_nodes(failed) == ["n1", "n2", "n4"]

      # One more entry changes what the step receives
      definition = steps.("1")

      more = %{
        "id" => "new",
        "source" => "n1",
        "source_port" => 0,
        "target" => "n4",
        "target_port" => 0
      }

      set_definition!(flow, update_in(definition["edges"], &[more | &1]))
      assert FlowExecutor.reused_nodes(failed) == ["n1", "n2"]
    end

    test "runs again in the error flow when it fails", %{flow: flow} = ctx do
      error_flow = active_flow_fixture(%{user: ctx.user, org: ctx.org})
      {:ok, flow} = Flows.set_error_flow(flow, error_flow.id)
      failed = run(flow, linear_definition([code(~s|raise "no"|)]))
      failed |> FlowExecutor.run_again() |> execute()
      assert length(FlowExecutions.list_executions_for_flow(error_flow.id)) == 2
    end

    test "refuses an execution that did not end", %{flow: flow} do
      assert {:error, :not_ended} =
               FlowExecutor.run_again(flow_execution_fixture(%{flow: flow}))
    end

    test "a flow that is not valid now fails with the reason", %{flow: flow} do
      failed = run(flow, linear_definition([code(~s|raise "no"|)]))
      {:ok, _} = Flows.update_flow(flow, %{definition: %{"version" => "1.0"}})
      assert {{:error, %{error: message}}, _} = failed |> FlowExecutor.run_again() |> execute()
      assert is_binary(message)
    end
  end

  describe "test_node/3" do
    test "runs one node with what it received, and a change that is not saved", %{flow: flow} do
      definition =
        linear_definition([code(~s|{41, %{"k" => 1}}|), code(~s|raise "no"|), code("input")])

      failed = run(flow, definition)
      fixed = put_in(definition, ["nodes", Access.at(2), "data", "code"], ~s|input + state["k"]|)

      assert {{:ok, %{output: 42}}, test} =
               failed |> FlowExecutor.test_node("n3", fixed) |> execute()

      assert %{kind: "node", target_node_id: "n3"} = test
      assert Map.keys(nodes(test)) == ["n1", "n2", "n3"]
      assert Flows.get_flow(flow.organization_id, flow.id).definition == definition
    end

    test "a step with many entries receives them again", %{flow: flow} do
      definition =
        definition(
          [
            node("n1", "start", {0, 0}, %{}),
            node("n2", "elixir_code", {0, 0}, %{"code" => ~s|{2, %{"a" => 1, "b" => 1}}|}),
            node("n3", "elixir_code", {0, 0}, %{"code" => ~s|{3, state}|}),
            node("n4", "elixir_code", {0, 0}, %{"code" => ~s|{4, %{"a" => 1, "b" => 2}}|}),
            node("n5", "elixir_code", {0, 0}, %{"code" => ~s|raise "no"|}),
            node("n6", "end", {0, 0}, %{})
          ],
          edges([
            {"n1", "n2"},
            {"n2", "n3"},
            {"n2", "n4"},
            {"n3", "n5"},
            {"n4", "n5"},
            {"n5", "n6"}
          ])
        )

      failed = run(flow, definition)
      received = %{input: %{"n3" => 3, "n4" => 4}, state: %{"a" => 1, "b" => 2}}
      assert FlowExecutor.received(failed, "n5", definition) == {:ok, received}

      fixed = put_in(definition, ["nodes", Access.at(4), "data", "code"], "[input, state]")

      assert {{:ok, %{output: [input, state]}}, _} =
               failed |> FlowExecutor.test_node("n5", fixed) |> execute()

      assert %{input: input, state: state} == received
    end

    test "an error in another node does not matter", %{flow: flow} do
      definition = linear_definition([code("1"), code("input + 1"), code("2")])
      done = run(flow, definition)
      broken = put_in(definition, ["nodes", Access.at(3), "data", "code"], "File.rm(")
      assert {{:ok, %{output: 2}}, _} = done |> FlowExecutor.test_node("n3", broken) |> execute()
    end

    test "the first node receives the input", %{flow: flow} do
      definition = linear_definition([code("1")])
      done = run(flow, definition, %{"a" => 1})

      assert {{:ok, %{output: %{"a" => 1}}}, _} =
               done |> FlowExecutor.test_node("n1", definition) |> execute()
    end

    test "a failure undoes nothing, starts no error flow and stays out of the history", ctx do
      error_flow = active_flow_fixture(%{user: ctx.user, org: ctx.org})
      {:ok, flow} = Flows.set_error_flow(ctx.flow, error_flow.id)
      definition = linear_definition([code("1")])
      done = run(flow, definition)
      broken = put_in(definition, ["nodes", Access.at(1), "data", "code"], ~s|raise "no"|)

      assert {{:error, _}, _} = done |> FlowExecutor.test_node("n2", broken) |> execute()
      assert FlowExecutions.list_executions_for_flow(error_flow.id) == []
      assert Enum.map(FlowExecutions.list_executions_for_flow(flow.id), & &1.id) == [done.id]
    end

    test "says when it cannot test", %{flow: flow} do
      definition =
        linear_definition([code(~s|raise "no"|), code("1"), {"approval", %{"title" => "Ok?"}}])

      failed = run(flow, definition)
      assert {:error, :no_data} = FlowExecutor.test_node(failed, "n3", definition)
      assert {:error, :not_found} = FlowExecutor.test_node(failed, "n9", definition)
      assert {:error, :waits_for_someone} = FlowExecutor.test_node(failed, "n4", definition)
    end

    test "finds the executions with data for a node", %{flow: flow} do
      failed = run(flow, linear_definition([code(~s|raise "no"|)]))
      done = run(flow, linear_definition([code("1")]))

      ids = fn id ->
        flow.id |> FlowExecutions.list_executions_with_result(id) |> Enum.map(& &1.id)
      end

      assert ids.(["n2"]) == [done.id]
      assert ids.([]) == [done.id, failed.id]
    end
  end

  describe "test_fix/2" do
    test "uses the saved answers and calls nothing", %{flow: flow} do
      stub_http(%{"/price" => {200, ~s|{"value": 5}|}})
      bad = &linear_definition([code("1"), http("price"), code(&1)])
      failed = run(flow, bad.(~s|input["body"]["wrong"] + 1|))
      assert requests() == ["/price"]

      fixed = bad.(~s|state["http_response"]["status"]|)
      assert {{:ok, %{output: 200}}, test} = failed |> FlowExecutor.test_fix(fixed) |> execute()
      assert test.kind == "fix"
      assert requests() == []
      assert FlowExecutions.last_fix_test(failed.id, fixed).id == test.id
      assert FlowExecutions.last_fix_test(failed.id, bad.("other")) == nil
    end

    test "a call after the fixed node also gives its saved answer, with the new state", ctx do
      stub_http()
      steps = &linear_definition([code(&1), http("log"), code(&2)])
      failed = run(ctx.flow, steps.(~s|{1, %{"n" => 1}}|, ~s|raise "no"|))
      assert requests() == ["/log"]

      fixed =
        steps.(
          ~s|{2, %{"n" => 2}}|,
          ~s|{state["n"], state["http_response"]["status"]} \|> Tuple.to_list()|
        )

      assert {{:ok, %{output: [2, 200]}}, test} =
               failed |> FlowExecutor.test_fix(fixed) |> execute()

      refute nodes(test)["n3"].reused
      assert requests() == []
    end

    test "stops at a call that has no saved answer, until a person allows it", %{flow: flow} do
      stub_http()
      steps = &linear_definition([code(&1), http("mail"), code(~s|input["status"]|)])
      failed = run(flow, steps.(~s|raise "no"|))

      assert {{:ok, %{halted: true}}, test} =
               failed |> FlowExecutor.test_fix(steps.("1")) |> execute()

      assert %{"n2" => %{status: "completed"}, "n3" => %{status: "halted"}} = nodes(test)
      assert requests() == []

      assert {:error, :not_waiting} = FlowExecutor.allow_call(test, "n2")
      assert {:ok, %{output: 200}} = FlowExecutor.allow_call(test, "n3")
      assert requests() == ["/mail"]
    end

    test "a call that the fix changed is a new call", %{flow: flow} do
      stub_http(%{"/wrong" => {404, "no"}})
      failed = run(flow, linear_definition([http("wrong")]))
      assert requests() == ["/wrong"]

      assert {{:ok, %{halted: true}}, _test} =
               failed |> FlowExecutor.test_fix(linear_definition([http("right")])) |> execute()

      assert requests() == []
    end

    test "undoes nothing, also what the failure already undid", %{flow: flow} do
      stub_http()
      undo = %{"undo_config" => %{"method" => "POST", "url" => "http://api.test/refund"}}
      steps = &linear_definition([http("charge", undo), code(&1)])
      failed = run(flow, steps.(~s|raise "no"|))
      assert requests() == ["/charge", "/refund"]

      assert {{:error, _}, test} =
               failed |> FlowExecutor.test_fix(steps.(~s|raise "still"|)) |> execute()

      assert nodes(test)["n2"].reused
      assert requests() == []
    end

    test "nobody waits for a delay", %{flow: flow} do
      steps = &linear_definition([code(&1), {"delay", %{"duration_ms" => 30_000}}])
      failed = run(flow, steps.(~s|raise "no"|))
      assert {{:ok, %{output: 1}}, _} = failed |> FlowExecutor.test_fix(steps.("1")) |> execute()
    end
  end
end
