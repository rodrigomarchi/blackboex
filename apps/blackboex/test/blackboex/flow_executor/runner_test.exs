defmodule Blackboex.FlowExecutor.RunnerTest do
  @moduledoc "How a flow walks its nodes: branches, failures, retries and undo."
  use Blackboex.DataCase, async: true

  @moduletag :integration

  import Blackboex.Samples.FlowTemplates.Builder, only: [definition: 2, edges: 1, node: 4]

  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutor
  alias Blackboex.FlowHttpStub

  setup [:create_user_and_org, :create_flow]

  defp n(id, type, data \\ %{}), do: node(id, type, {0, 0}, data)
  defp code(id, code, data \\ %{}), do: n(id, "elixir_code", Map.put(data, "code", code))

  defp http(data), do: Map.merge(%{"method" => "POST", "url" => "http://api.test/do"}, data)

  defp run(flow, definition, input \\ %{}) do
    outcome = flow |> set_definition!(definition) |> FlowExecutor.execute_sync(input)
    {_ok, %{execution_id: id}} = outcome
    {outcome, FlowExecutions.get_execution(id)}
  end

  defp statuses(execution), do: Map.new(execution.node_executions, &{&1.node_id, &1.status})

  # Tells the test about each request, and answers with the status `fun` returns
  defp stub_http(fun) do
    test_pid = self()

    Req.Test.stub(FlowHttpStub, fn conn ->
      send(test_pid, {:request, conn.method, conn.request_path})
      Plug.Conn.send_resp(conn, fun.(conn), "")
    end)
  end

  defp requests(acc \\ []) do
    receive do
      {:request, method, path} -> requests([{method, path} | acc])
    after
      0 -> Enum.reverse(acc)
    end
  end

  describe "branches" do
    test "only the nodes of the branch taken run", %{flow: flow} do
      definition =
        definition(
          [
            n("n1", "start"),
            n("n2", "condition", %{"expression" => "input[\"port\"]"}),
            code("n3", ~s|"zero"|),
            n("n4", "end"),
            code("n5", ~s|raise "must not run"|),
            code("n6", ~s|raise "must not run"|),
            n("n7", "end")
          ],
          edges([
            {"n1", "n2"},
            {"n2", "n3"},
            {"n3", "n4"},
            {"n2", 1, "n5"},
            {"n5", "n6"},
            {"n6", "n7"}
          ])
        )

      assert {{:ok, %{output: "zero"}}, execution} = run(flow, definition, %{"port" => 0})

      assert statuses(execution) == %{
               "n1" => "completed",
               "n2" => "completed",
               "n3" => "completed",
               "n4" => "completed",
               "n5" => "skipped",
               "n6" => "skipped",
               "n7" => "skipped"
             }
    end

    test "a condition that matches no port fails the flow", %{flow: flow} do
      definition =
        definition(
          [n("n1", "start"), n("n2", "condition", %{"expression" => "7"}), n("n3", "end")],
          edges([{"n1", "n2"}, {"n2", "n3"}])
        )

      assert {{:error, %{error: error}}, %{status: "failed"}} = run(flow, definition)
      assert error =~ "no branch produced a result"
    end

    test "nodes after the same node run at the same time", %{flow: flow} do
      sleep = ":timer.sleep(400); input"

      definition =
        definition(
          [
            n("n1", "start"),
            code("n2", sleep),
            code("n3", sleep),
            code("n4", sleep),
            n("n5", "end"),
            n("n6", "end"),
            n("n7", "end")
          ],
          edges([
            {"n1", "n2"},
            {"n1", "n3"},
            {"n1", "n4"},
            {"n2", "n5"},
            {"n3", "n6"},
            {"n4", "n7"}
          ])
        )

      assert {{:ok, _outcome}, execution} = run(flow, definition)
      nodes = Enum.filter(execution.node_executions, &(&1.node_id in ["n2", "n3", "n4"]))
      assert length(nodes) == 3

      # The last one starts before the first one ends, also in a slow computer
      last_start = nodes |> Enum.map(& &1.started_at) |> Enum.max(DateTime)
      first_end = nodes |> Enum.map(& &1.finished_at) |> Enum.min(DateTime)
      assert DateTime.before?(last_start, first_end)
    end

    test "a flow with too many nodes does not run", %{flow: flow} do
      steps = List.duplicate({"elixir_code", %{"code" => "input"}}, 99)
      assert {{:error, %{error: error}}, execution} = run(flow, linear_definition(steps))
      assert error =~ "exceeds maximum of 100 nodes"
      assert execution.node_executions == []
    end
  end

  describe "branches that join" do
    @port %{"expression" => ~s|input["port"]|}

    test "after a decision, the step runs once with what the branch gave", %{flow: flow} do
      definition =
        definition(
          [
            n("n1", "start"),
            n("n2", "condition", @port),
            code("n3", ~s|{"zero", Map.put(state, "by", "n3")}|),
            code("n4", ~s|{"one", Map.put(state, "by", "n4")}|),
            code("n5", ~s|"\#{input} by \#{state["by"]}"|),
            n("n6", "end")
          ],
          edges([
            {"n1", "n2"},
            {"n2", 0, "n3"},
            {"n2", 1, "n4"},
            {"n3", "n5"},
            {"n4", "n5"},
            {"n5", "n6"}
          ])
        )

      assert {{:ok, %{output: "zero by n3"}}, one} = run(flow, definition, %{"port" => 0})
      assert %{"n4" => "skipped", "n5" => "completed"} = statuses(one)
      assert {{:ok, %{output: "one by n4"}}, other} = run(flow, definition, %{"port" => 1})
      assert length(other.node_executions) == 6
    end

    test "a branch can have nothing in it", %{flow: flow} do
      definition =
        definition(
          [
            n("n1", "start"),
            n("n2", "condition", @port),
            code("n3", ~s|%{"port" => "changed"}|),
            n("n4", "end")
          ],
          edges([{"n1", "n2"}, {"n2", "n3"}, {"n3", "n4"}, {"n2", 1, "n4"}])
        )

      assert {{:ok, %{output: %{"port" => "changed"}}}, _} =
               run(flow, definition, %{"port" => 0})

      assert {{:ok, %{output: %{"port" => 1}}}, _} = run(flow, definition, %{"port" => 1})
    end

    test "at the same time, the step waits for all and has each result by its step", ctx do
      definition =
        definition(
          [
            code("n2", ~s|{1, Map.put(state, "slow", true)}|),
            n("n1", "start", %{
              "state_schema" => [%{"name" => "x", "type" => "string", "initial_value" => "old"}]
            }),
            code("n3", ~s|:timer.sleep(100); {2, Map.put(state, "x", "new")}|),
            code("n4", ~s|{input, state}; %{"input" => input, "state" => state}|),
            n("n5", "end")
          ],
          edges([{"n1", "n2"}, {"n1", "n3"}, {"n2", "n4"}, {"n3", "n4"}, {"n4", "n5"}])
        )

      # The branch that did not touch `x` has the old value, which does not win
      assert {{:ok, %{output: output}}, execution} = run(ctx.flow, definition)
      assert output["input"] == %{"n2" => 1, "n3" => 2}
      assert output["state"] == %{"slow" => true, "start" => %{}, "x" => "new"}
      assert length(execution.node_executions) == 5
    end

    test "has only the branches that arrived, always by their step", %{flow: flow} do
      definition =
        definition(
          [
            n("n1", "start"),
            code("n2", "2"),
            n("n3", "condition", @port),
            code("n4", "4"),
            n("n5", "end")
          ],
          edges([{"n1", "n2"}, {"n1", "n3"}, {"n3", "n4"}, {"n2", "n5"}, {"n4", "n5"}])
        )

      assert {{:ok, %{output: %{"n2" => 2, "n4" => 4} = all}}, _} =
               run(flow, definition, %{"port" => 0})

      assert map_size(all) == 2
      assert {{:ok, %{output: some}}, _} = run(flow, definition, %{"port" => 1})
      assert some == %{"n2" => 2}
    end

    test "a step that no branch reaches is left out, with what comes after it", %{flow: flow} do
      definition =
        definition(
          [
            n("n1", "start"),
            n("n2", "condition", @port),
            code("n3", "3"),
            code("n4", "4"),
            n("n5", "end"),
            n("n6", "end")
          ],
          edges([
            {"n1", "n2"},
            {"n2", 0, "n3"},
            {"n2", 1, "n4"},
            {"n3", "n5"},
            {"n4", "n5"},
            {"n2", 2, "n6"}
          ])
        )

      assert {{:ok, %{output: %{"port" => 2}}}, execution} = run(flow, definition, %{"port" => 2})
      assert %{"n3" => "skipped", "n4" => "skipped", "n5" => "skipped"} = statuses(execution)
    end

    test "many of them in a row cost nothing", %{flow: flow} do
      add = ~s|input["n1"] \|\| input \|> Map.values() \|> Enum.max() \|> Kernel.+(1)|

      nodes =
        for id <- 2..91, do: code("n#{id}", if(rem(id, 3) == 1, do: add, else: "input"))

      links =
        for join <- 4..91//3,
            before = if(join == 4, do: "n1", else: "n#{join - 3}"),
            side <- ["n#{join - 2}", "n#{join - 1}"],
            edge <- [{before, side}, {side, "n#{join}"}],
            do: edge

      definition =
        definition(
          [n("n1", "start") | nodes] ++ [n("n92", "end")],
          edges(links ++ [{"n91", "n92"}])
        )

      assert {{:ok, %{output: 30, duration_ms: duration_ms}}, _} = run(flow, definition, 0)
      assert duration_ms < 10_000
    end
  end

  describe "data between nodes" do
    test "is always JSON, so it is the same live and from the database", %{flow: flow} do
      steps = [
        {"elixir_code", %{"code" => "{%{status: :ok}, Map.put(state, :when, ~D[2026-01-02])}"}},
        {"elixir_code", %{"code" => ~s|[input["status"], state["when"]]|}}
      ]

      assert {{:ok, %{output: ["ok", "2026-01-02"]}}, _execution} =
               run(flow, linear_definition(steps))
    end

    test "a value that is not JSON fails its node", %{flow: flow} do
      steps = [{"elixir_code", %{"code" => "{1, 2, 3}"}}]
      assert {{:error, %{error: error}}, execution} = run(flow, linear_definition(steps))
      assert error =~ "cannot be saved as JSON"
      assert statuses(execution)["n2"] == "failed"
    end

    @tag :capture_log
    test "a node whose process dies fails the flow and not the server", %{flow: flow} do
      stub_http(fn _conn -> exit(:out) end)

      assert {{:error, %{error: "node crashed: :out"}}, %{status: "failed"}} =
               run(flow, linear_definition([{"http_request", http(%{})}]))
    end

    test "a skip condition that fails does not skip the node", %{flow: flow} do
      steps = [
        {"elixir_code", %{"code" => "1", "skip_condition" => ~s|String.length(input["a"]) > 0|}}
      ]

      assert {{:ok, %{output: 1}}, _execution} = run(flow, linear_definition(steps))
    end
  end

  describe "retries" do
    @tag :capture_log
    test "stop after max_retries", %{flow: flow} do
      stub_http(fn _conn -> 503 end)
      steps = [{"http_request", http(%{"max_retries" => 1})}]

      assert {{:error, %{error: "HTTP 503" <> _rest = error}}, execution} =
               run(flow, linear_definition(steps))

      assert error =~ "(tried 2 times)"
      assert length(requests()) == 2
      assert statuses(execution)["n2"] == "failed"
    end

    test "do not happen with max_retries 0, or with an error that would repeat", %{flow: flow} do
      stub_http(fn _conn -> 503 end)
      run(flow, linear_definition([{"http_request", http(%{"max_retries" => 0})}]))
      assert length(requests()) == 1

      stub_http(fn _conn -> 404 end)
      run(flow, linear_definition([{"http_request", http(%{"max_retries" => 3})}]))
      assert length(requests()) == 1
    end

    test "continue the flow when one works", %{flow: flow} do
      {:ok, counter} = Agent.start_link(fn -> 0 end)

      stub_http(fn _conn ->
        if Agent.get_and_update(counter, &{&1, &1 + 1}) == 0, do: 503, else: 200
      end)

      steps = [{"http_request", http(%{"max_retries" => 2})}]
      assert {{:ok, %{output: %{"status" => 200}}}, _} = run(flow, linear_definition(steps))
      assert length(requests()) == 2
    end
  end

  describe "the secrets of the project" do
    test "go to the other system, and never to who reads the execution", %{flow: flow} do
      project_env_var_fixture(%{
        project_id: flow.project_id,
        organization_id: flow.organization_id,
        name: "TOKEN",
        value: "a-secret-of-the-shop"
      })

      test = self()

      Req.Test.stub(FlowHttpStub, fn conn ->
        [sent] = Plug.Conn.get_req_header(conn, "authorization")
        send(test, {:sent, sent})
        status = if conn.request_path == "/bad", do: 400, else: 200
        conn |> Plug.Conn.put_status(status) |> Req.Test.json(%{"you_sent" => sent})
      end)

      call =
        http(%{"auth_type" => "bearer", "auth_config" => %{"token" => "{{env.TOKEN}}"}})

      bad = Map.put(call, "url", "http://api.test/bad")
      steps = [{"http_request", call}, {"http_request", bad}]
      {{:error, %{error: error}}, execution} = run(flow, linear_definition(steps))

      assert_received {:sent, "Bearer a-secret-of-the-shop"}
      assert error =~ "Bearer {{env.TOKEN}}"

      hidden = FlowExecutions.hide_secrets(execution)
      assert [_start, first, _second] = Enum.sort_by(hidden.node_executions, & &1.node_id)
      assert first.output["output"]["body"] == %{"you_sent" => "Bearer {{env.TOKEN}}"}
      refute inspect(hidden.node_executions) =~ "a-secret-of-the-shop"
    end
  end

  describe "undo" do
    defp with_undo(path) do
      http(%{
        "url" => "http://api.test/#{path}",
        "undo_config" => %{"method" => "DELETE", "url" => "http://api.test/#{path}"}
      })
    end

    test "reverts the completed nodes, last first, when a later one fails", %{flow: flow} do
      stub_http(fn _conn -> 200 end)

      steps = [
        {"http_request", with_undo("a")},
        {"http_request", with_undo("b")},
        {"elixir_code", %{"code" => ~s|raise "boom"|}}
      ]

      assert {{:error, %{error: "boom"}}, _execution} = run(flow, linear_definition(steps))

      assert requests() == [
               {"POST", "/a"},
               {"POST", "/b"},
               {"DELETE", "/b"},
               {"DELETE", "/a"}
             ]
    end

    test "says in the step if it was undone", %{flow: flow} do
      stub_http(fn conn ->
        if conn.method == "DELETE" and conn.request_path == "/b", do: 403, else: 200
      end)

      steps = [
        {"http_request", with_undo("a")},
        {"http_request", with_undo("b")},
        {"elixir_code", %{"code" => ~s|raise "boom"|}}
      ]

      {_failed, execution} = run(flow, linear_definition(steps))
      nodes = Map.new(execution.node_executions, &{&1.node_id, &1})

      assert %{undone: nil} = nodes["n1"]
      assert %{undone: true, undo_error: nil} = nodes["n2"]
      assert %{undone: false, undo_error: "HTTP 403" <> _} = nodes["n3"]
    end

    test "leaves out a node that its skip condition skipped", %{flow: flow} do
      stub_http(fn _conn -> 200 end)

      steps = [
        {"http_request", Map.put(with_undo("a"), "skip_condition", "true")},
        {"elixir_code", %{"code" => ~s|raise "stop"|}}
      ]

      assert {{:error, %{error: "stop"}}, _execution} = run(flow, linear_definition(steps))
      assert requests() == []
    end

    test "does not happen when the flow completes", %{flow: flow} do
      stub_http(fn _conn -> 200 end)
      assert {{:ok, _}, _} = run(flow, linear_definition([{"http_request", with_undo("a")}]))
      assert requests() == [{"POST", "/a"}]
    end

    test "includes a branch that completes after the other one failed", %{flow: flow} do
      stub_http(fn _conn ->
        Process.sleep(300)
        200
      end)

      definition =
        definition(
          [
            n("n1", "start"),
            n("n2", "http_request", with_undo("a")),
            code("n3", ~s|raise "boom"|),
            code("n4", ~s|raise "must not run"|),
            n("n5", "end")
          ],
          edges([{"n1", "n2"}, {"n1", "n3"}, {"n2", "n4"}, {"n4", "n5"}])
        )

      assert {{:error, %{error: "boom"}}, execution} = run(flow, definition)
      assert requests() == [{"POST", "/a"}, {"DELETE", "/a"}]
      refute Map.has_key?(statuses(execution), "n4")
    end
  end
end
