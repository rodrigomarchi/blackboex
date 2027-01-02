defmodule Blackboex.FlowExecutor.ResumeTest do
  @moduledoc "Flows that stop and continue: events, timeouts, sub-flows and deploys."
  use Blackboex.DataCase, async: true
  use Oban.Testing, repo: Blackboex.Repo

  @moduletag :integration

  import Blackboex.Samples.FlowTemplates.Builder, only: [definition: 2, edges: 1, node: 4]
  import Ecto.Query, only: [from: 2]

  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutions.FlowExecution
  alias Blackboex.FlowExecutor
  alias Blackboex.FlowHttpStub
  alias Blackboex.Workers.FlowExecutionWorker

  setup [:create_user_and_org, :create_flow]

  setup do
    test_pid = self()

    Req.Test.stub(FlowHttpStub, fn conn ->
      key = Plug.Conn.get_req_header(conn, "idempotency-key")
      send(test_pid, {:request, conn.request_path, key, self()})

      if conn.request_path == "/slow" do
        receive do
          :answer -> :ok
        after
          2_000 -> :ok
        end
      end

      Req.Test.json(conn, %{"path" => conn.request_path})
    end)
  end

  defp wait(event), do: {"webhook_wait", %{"event_type" => event}}
  defp code(code), do: {"elixir_code", %{"code" => code}}
  defp post(path), do: {"http_request", %{"method" => "POST", "url" => "http://api.test#{path}"}}

  defp set_steps!(flow, steps), do: set_definition!(flow, linear_definition(steps))

  defp start(flow, steps, input \\ %{}) do
    {:ok, outcome} = flow |> set_steps!(steps) |> FlowExecutor.execute_sync(input)
    outcome
  end

  defp get(id), do: FlowExecutions.get_execution(id)
  defp node_status(id, node), do: Enum.find(get(id).node_executions, &(&1.node_id == node)).status

  defp child_of(id), do: Repo.get_by!(FlowExecution, parent_execution_id: id)

  # What a deploy does: the process stops, nobody saves anything, and the lease expires
  defp kill_while(path, fun) do
    task = Task.Supervisor.async_nolink(Blackboex.TaskSupervisor, fun)
    assert_receive {:request, ^path, key, _pid}, 2_000
    Process.exit(task.pid, :kill)
    ref = task.ref
    assert_receive {:DOWN, ^ref, _, _, :killed}
    key
  end

  defp expire_leases do
    past = DateTime.add(DateTime.utc_now(), -1, :second)

    Repo.update_all(from(e in FlowExecution, where: not is_nil(e.lease_until)),
      set: [lease_until: past]
    )
  end

  defp recover do
    expire_leases()
    assert :ok = perform_job(FlowExecutionWorker, %{})
    for job <- all_enqueued(worker: FlowExecutionWorker), do: job.args
  end

  describe "webhook" do
    test "continues with the payload as input and the same state", %{flow: flow} do
      steps = [
        code(~s|{input, Map.put(state, "asked_by", input["who"])}|),
        post("/before"),
        wait("approval"),
        code(~s|[input["approved"], state["asked_by"]]|)
      ]

      assert %{halted: true, event_type: "approval", execution_id: id} =
               start(flow, steps, %{"who" => "ana"})

      assert get(id).status == "halted"
      assert node_status(id, "n4") == "halted"
      assert_received {:request, "/before", _, _}

      assert {:ok, %{output: [true, "ana"], execution_id: ^id}} =
               FlowExecutor.resume(id, "approval", %{"approved" => true})

      assert get(id).status == "completed"
      refute_received {:request, "/before", _, _}
    end

    test "is refused for another event, and the second time", %{flow: flow} do
      %{execution_id: id} = start(flow, [wait("approval")])

      assert {:error, :not_waiting} = FlowExecutor.resume(id, "payment", %{})
      assert get(id).status == "halted"
      assert {:ok, %{output: %{"n" => 1}}} = FlowExecutor.resume(id, "approval", %{"n" => 1})
      assert {:error, :not_waiting} = FlowExecutor.resume(id, "approval", %{"n" => 2})
      assert get(id).output == %{"n" => 1}
    end

    test "can stop a flow more than once", %{flow: flow} do
      steps = [wait("first"), code(~s|{input, Map.put(state, "a", input["v"])}|), wait("second")]
      %{execution_id: id} = start(flow, steps ++ [code(~s|state["a"] + input["v"]|)])

      assert {:ok, %{halted: true, event_type: "second"}} =
               FlowExecutor.resume(id, "first", %{"v" => 1})

      assert {:ok, %{output: 3}} = FlowExecutor.resume(id, "second", %{"v" => 2})
    end

    test "an error after it fails the flow", %{flow: flow} do
      %{execution_id: id} = start(flow, [wait("go"), code(~s|raise "late"|)])
      assert {:error, %{error: "late"}} = FlowExecutor.resume(id, "go", %{})
      assert get(id).status == "failed"
    end

    test "parallel branches can each wait for their own", %{flow: flow} do
      n = &node(&1, &2, {0, 0}, &3)

      definition =
        definition(
          [
            n.("n1", "start", %{}),
            n.("n2", "webhook_wait", %{"event_type" => "a"}),
            n.("n3", "webhook_wait", %{"event_type" => "b"}),
            n.("n4", "end", %{}),
            n.("n5", "end", %{})
          ],
          edges([{"n1", "n2"}, {"n1", "n3"}, {"n2", "n4"}, {"n3", "n5"}])
        )

      {:ok, %{halted: true, execution_id: id}} =
        flow |> set_definition!(definition) |> FlowExecutor.execute_sync(%{})

      assert {:ok, %{halted: true, event_type: "a"}} = FlowExecutor.resume(id, "b", %{"b" => 1})
      assert {:ok, %{output: %{"a" => 1}}} = FlowExecutor.resume(id, "a", %{"a" => 1})
    end

    test "branches that wait join after the last event", %{flow: flow} do
      wait = &node(&1, "webhook_wait", {0, 0}, %{"event_type" => &2})

      definition =
        definition(
          [
            node("n1", "start", {0, 0}, %{}),
            wait.("n2", "paid"),
            wait.("n3", "sent"),
            node("n4", "end", {0, 0}, %{})
          ],
          edges([{"n1", "n2"}, {"n1", "n3"}, {"n2", "n4"}, {"n3", "n4"}])
        )

      {:ok, %{halted: true, execution_id: id}} =
        flow |> set_definition!(definition) |> FlowExecutor.execute_sync(%{})

      assert {:ok, %{halted: true}} = FlowExecutor.resume(id, "sent", %{"by" => "post"})
      assert {:ok, %{output: output}} = FlowExecutor.resume(id, "paid", %{"with" => "card"})
      assert output == %{"n2" => %{"with" => "card"}, "n3" => %{"by" => "post"}}
    end

    test "an event that arrives while another branch runs is not lost", %{flow: flow} do
      n = &node(&1, &2, {0, 0}, &3)
      {"http_request", slow} = post("/slow")

      definition =
        definition(
          [
            n.("n1", "start", %{}),
            n.("n2", "webhook_wait", %{"event_type" => "a"}),
            n.("n3", "http_request", slow),
            n.("n4", "end", %{}),
            n.("n5", "end", %{})
          ],
          edges([{"n1", "n2"}, {"n1", "n3"}, {"n2", "n4"}, {"n3", "n5"}])
        )

      flow = set_definition!(flow, definition)
      {:ok, %{id: id}} = FlowExecutions.create_execution(flow, %{})

      task =
        Task.Supervisor.async_nolink(Blackboex.TaskSupervisor, fn -> FlowExecutor.execute(id) end)

      assert_receive {:request, "/slow", _, http}, 10_000
      wait_until(fn -> node_status(id, "n2") == "halted" end)

      assert {:ok, %{running: true}} = FlowExecutor.resume(id, "a", %{"a" => 1})
      send(http, :answer)
      assert {:ok, %{output: %{"a" => 1}}} = Task.await(task)
    end

    test "an edited flow continues as it was when it started", %{flow: flow} do
      %{execution_id: id} = start(flow, [wait("go"), code(~s|"old"|)])
      set_steps!(flow, [code(~s|"new"|)])
      assert {:ok, %{output: "old"}} = FlowExecutor.resume(id, "go", %{})
    end
  end

  describe "timeout of the wait" do
    test "continues the flow and says so", %{flow: flow} do
      steps = [
        code(~s|{input, Map.put(state, "kept", 1)}|),
        {"webhook_wait", %{"event_type" => "go", "timeout_ms" => 60_000}},
        code(~s|[input["timed_out"], state["kept"]]|)
      ]

      %{execution_id: id} = start(flow, steps)
      args = %{execution_id: id, timed_out_node: "n3"}

      assert_enqueued(
        worker: FlowExecutionWorker,
        args: args,
        scheduled_at: {DateTime.add(DateTime.utc_now(), 60), delta: 5}
      )

      assert :ok = perform_job(FlowExecutionWorker, args)
      assert get(id).output == [true, 1]
      assert {:error, :not_waiting} = FlowExecutor.resume(id, "go", %{})
    end

    test "does nothing when the event arrived", %{flow: flow} do
      %{execution_id: id} = start(flow, [wait("go")])
      {:ok, _} = FlowExecutor.resume(id, "go", %{"ok" => 1})

      assert :ok = perform_job(FlowExecutionWorker, %{execution_id: id, timed_out_node: "n2"})
      assert get(id).output == %{"ok" => 1}
    end
  end

  describe "sub-flow that waits" do
    setup %{user: user, org: org} do
      %{child: flow_fixture(%{user: user, org: org})}
    end

    defp sub_flow(child), do: {"sub_flow", %{"flow_id" => child.id}}

    test "stops its parent, which continues with its output", %{flow: flow, child: child} do
      set_steps!(child, [wait("go"), code(~s|input["v"] * 2|)])

      assert %{halted: true, event_type: "go", execution_id: id} =
               start(flow, [sub_flow(child), code("input + 1")])

      # The URL of the parent takes the event
      assert {:ok, %{output: 21}} = FlowExecutor.resume(id, "go", %{"v" => 10})
      assert child_of(id).status == "completed"
    end

    test "wakes its parent when it is resumed by itself", %{flow: flow, child: child} do
      set_steps!(child, [wait("go")])
      %{execution_id: id} = start(flow, [sub_flow(child)])

      assert {:ok, %{output: %{"v" => 1}}} =
               FlowExecutor.resume(child_of(id).id, "go", %{"v" => 1})

      assert_enqueued(worker: FlowExecutionWorker, args: %{execution_id: id})
      assert :ok = perform_job(FlowExecutionWorker, %{execution_id: id})
      assert get(id).output == %{"v" => 1}
    end

    test "tells its parent about each event", %{flow: flow, child: child} do
      set_steps!(child, [wait("one"), wait("two")])
      %{execution_id: id} = start(flow, [sub_flow(child)])

      assert {:ok, %{halted: true, event_type: "two"}} = FlowExecutor.resume(id, "one", %{})
      assert {:ok, %{output: %{"v" => 2}}} = FlowExecutor.resume(id, "two", %{"v" => 2})
    end

    test "works through two levels", %{flow: flow, child: child, user: user, org: org} do
      grandchild = flow_fixture(%{user: user, org: org})
      set_steps!(grandchild, [wait("deep")])
      set_steps!(child, [sub_flow(grandchild)])
      %{execution_id: id, event_type: "deep"} = start(flow, [sub_flow(child)])

      assert {:ok, %{output: %{"v" => 1}}} = FlowExecutor.resume(id, "deep", %{"v" => 1})
    end

    test "fails its parent when it fails later", %{flow: flow, child: child} do
      set_steps!(child, [wait("go"), code(~s|raise "child"|)])
      %{execution_id: id} = start(flow, [sub_flow(child)])
      assert {:error, %{error: "The flow “" <> _}} = FlowExecutor.resume(id, "go", %{})
    end

    test "that takes too long is cancelled", %{flow: flow, child: child} do
      set_steps!(child, [code(":timer.sleep(3000)")])
      flow = set_steps!(flow, [{"sub_flow", %{"flow_id" => child.id, "timeout_ms" => 200}}])

      assert {:error, %{error: "The flow “" <> _, execution_id: id}} =
               FlowExecutor.execute_sync(flow, %{})

      assert child_of(id).status == "failed"
    end

    test "that calls itself stops at the depth limit", %{flow: flow} do
      flow = set_steps!(flow, [sub_flow(flow)])
      assert {:error, %{error: error}} = FlowExecutor.execute_sync(flow, %{})
      assert error =~ "more than 5 flows inside one another"
    end
  end

  describe "deploy" do
    test "in the middle of a node: that node runs again, the ones before do not", %{flow: flow} do
      flow = set_steps!(flow, [post("/done"), post("/slow"), code(~s|input["body"]["path"]|)])
      # A request that waits for the flow, not a job
      key = kill_while("/slow", fn -> FlowExecutor.execute_sync(flow, %{}) end)
      assert_received {:request, "/done", _, _}

      assert [%{"execution_id" => id} = args] = recover()
      assert get(id).status == "running"
      assert :ok = perform_job(FlowExecutionWorker, args)

      assert get(id).output == "/slow"
      assert get(id).recoveries == 1
      # The API can see that it is the same request
      assert_received {:request, "/slow", ^key, _}
      refute_received {:request, "/done", _, _}
    end

    test "in a sub-flow: the parent finds the same one", %{flow: flow, user: user, org: org} do
      child = flow_fixture(%{user: user, org: org})
      set_steps!(child, [post("/done"), post("/slow")])
      flow = set_steps!(flow, [{"sub_flow", %{"flow_id" => child.id}}])
      kill_while("/slow", fn -> FlowExecutor.execute_sync(flow, %{}) end)

      # Only the parent: it continues the child
      assert [%{"execution_id" => id} = args] = recover()
      child_id = child_of(id).id
      assert :ok = perform_job(FlowExecutionWorker, args)

      assert get(id).status == "completed"
      assert child_of(id).id == child_id
      assert_received {:request, "/done", _, _}
      refute_received {:request, "/done", _, _}
    end

    test "after an event arrived: its payload is not lost", %{flow: flow} do
      %{execution_id: id} = start(flow, [wait("go"), post("/slow"), code("state")])
      kill_while("/slow", fn -> FlowExecutor.resume(id, "go", %{"v" => 1}) end)

      assert [args] =
               for(%{"execution_id" => ^id} = a <- recover(), a == %{"execution_id" => id}, do: a)

      assert :ok = perform_job(FlowExecutionWorker, args)
      assert get(id).status == "completed"
    end

    test "while a flow waits changes nothing", %{flow: flow} do
      %{execution_id: id} = start(flow, [wait("go")])
      expire_leases()
      assert FlowExecutions.list_interrupted() == []
      assert {:ok, %{output: %{}}} = FlowExecutor.resume(id, "go", %{})
    end

    test "during a failure: the flow still fails and is undone", %{flow: flow} do
      flow = set_steps!(flow, [code("input"), code("input")])
      {:ok, %{id: id}} = FlowExecutions.create_execution(flow, %{})
      {:ok, _} = FlowExecutions.claim(id)
      saved = FlowExecutions.start_node_execution(id, "n1", :start)
      {:ok, _} = FlowExecutions.fail_node_execution(saved, "boom")

      expire_leases()
      assert {:error, %{error: "boom"}} = FlowExecutor.execute(id)
    end
  end

  describe "one process at a time" do
    test "an execution that runs is left alone until its lease expires", %{flow: flow} do
      flow = set_steps!(flow, [code("input")])
      {:ok, %{id: id}} = FlowExecutions.create_execution(flow, %{})
      {:ok, _execution} = FlowExecutions.claim(id)

      assert :busy = FlowExecutions.claim(id)
      assert {:ok, %{running: true}} = FlowExecutor.execute(id)
      assert FlowExecutions.list_interrupted() == []

      expire_leases()
      assert [%{id: ^id}] = FlowExecutions.list_interrupted()
      :ok = FlowExecutions.renew_lease(id)
      assert FlowExecutions.list_interrupted() == []
    end

    test "a flow that stops the server each time is given up", %{flow: flow} do
      flow = set_steps!(flow, [code("input")])
      {:ok, %{id: id}} = FlowExecutions.create_execution(flow, %{})
      Repo.update_all(FlowExecution, set: [status: "running", recoveries: 21])

      assert {:error, %{error: error}} = FlowExecutor.execute(id)
      assert error =~ "the server stopped 21 times"
    end

    test "an execution that ended does not run again", %{flow: flow} do
      %{execution_id: id} = start(flow, [post("/once")])
      assert_received {:request, "/once", _, _}
      assert {:ok, %{output: _}} = FlowExecutor.execute(id)
      refute_received {:request, "/once", _, _}
    end
  end

  defp wait_until(fun, tries \\ 100) do
    cond do
      fun.() -> :ok
      tries == 0 -> flunk("it did not happen in time")
      true -> Process.sleep(10) && wait_until(fun, tries - 1)
    end
  end
end
