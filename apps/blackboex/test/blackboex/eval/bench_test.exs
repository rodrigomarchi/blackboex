defmodule Blackboex.Eval.BenchTest do
  use Blackboex.DataCase, async: false

  import Mox

  alias Blackboex.Eval.Bench
  alias Blackboex.Eval.Bench.Job
  alias Blackboex.Eval.Bench.Jobs
  alias Blackboex.Flows
  alias Blackboex.LLM.ClientMock
  alias Blackboex.Samples.FlowTemplates.LeadScoring

  @moduletag :unit
  @moduletag :capture_log

  setup [:create_user_and_org, :create_project]

  # A lead that qualifies, for the examples of the flows
  @lead %{"name" => "Ana", "budget" => 5000}

  defp answers(text) do
    stub(ClientMock, :stream_text, fn _prompt, opts ->
      text = flow_or_examples(opts, text, @lead)
      {:ok, stream_response_fixture(text, %{input_tokens: 10, output_tokens: 5})}
    end)
  end

  defp job(id), do: Enum.find(Jobs.all(), &(&1.id == id))

  defp flow_answer(definition), do: "~~~json\n#{Jason.encode!(definition)}\n~~~\nSummary: done"

  defp lead_scoring(from, to) do
    LeadScoring.definition() |> Jason.encode!() |> String.replace(from, to) |> Jason.decode!()
  end

  test "every job has its own name and something to check" do
    jobs = Jobs.all()
    assert jobs == Enum.uniq_by(jobs, & &1.id)
    assert Enum.all?(jobs, &(&1.checks != []))
  end

  test "a flow that does what was asked is right, and leaves nothing behind", ctx do
    answers(flow_answer(lead_scoring("> 1000", ">= 1000")))
    result = Bench.run_job(job("flow_change_limit"), ctx.project, ctx.user.id)

    assert %{verdict: :right, problems: [], calls: 2} = result
    assert Flows.list_for_project(ctx.project.id) == []
  end

  test "a flow that runs and does something else is wrong, and says where", ctx do
    answers(flow_answer(lead_scoring("Log Lead", "Another name")))
    result = Bench.run_job(job("flow_change_limit"), ctx.project, ctx.user.id)

    assert result.verdict == :wrong
    assert Enum.any?(result.problems, &(&1 =~ ~s("budget":1000)))
    assert "n2 changed" in result.problems
  end

  test "a new variable in the start is not a change of that step", ctx do
    more = ~S("state_schema":[{"name":"extra","type":"string","initial_value":""},)
    definition = lead_scoring(~s("state_schema":[), more)
    definition = definition |> Jason.encode!() |> String.replace("> 1000", ">= 1000")
    answers(definition |> Jason.decode!() |> flow_answer())

    assert %{problems: []} =
             Bench.run_job(job("flow_change_limit"), ctx.project, ctx.user.id)
  end

  test "an answer that cannot be used is not a wrong one", ctx do
    answers("~~~json\n{")
    assert %{verdict: :stopped} = Bench.run_job(job("flow_cart"), ctx.project, ctx.user.id)
  end

  test "a playground is run to see what it prints", ctx do
    answers("""
    ```elixir
    IO.puts("South: 250")
    IO.puts("North: 150")
    ```
    """)

    assert %{verdict: :right} =
             Bench.run_job(job("playground_change"), ctx.project, ctx.user.id)
  end

  test "the code of an API runs with the hidden tests" do
    source = [%{path: "/src/handler.ex", content: "def handle(%{\"x\" => x}), do: %{y: x}"}]
    checks = [{"same", ~s|assert call(%{"x" => 1})["y"] == 1|}, {"more", "assert call(%{})"}]
    job = %Job{id: "x", kind: :api, request: "", checks: checks}

    assert ["more: " <> _error] = Bench.Grader.problems(job, source, nil)
  end

  test "jobs run one at a time, until the limit of cost or the first that is not right", ctx do
    jobs = [job("flow_change_limit"), job("flow_cart"), job("flow_tickets")]
    answers(flow_answer(lead_scoring("> 1000", ">= 1000")))

    assert Bench.run(jobs, ctx.project, ctx.user.id, 0) == []

    assert [%{verdict: :right}, %{job: "flow_cart", verdict: :wrong}] =
             Bench.run(jobs, ctx.project, ctx.user.id, 1_000_000)
  end

  test "what passed does not run again, until its request or its checks change" do
    [one, two] = [job("flow_cart"), job("flow_tickets")]
    passed = Bench.passed(%{}, [one, two], [%{job: one.id, verdict: :right}])

    assert Bench.pending([one, two], passed) == [two]
    assert Bench.pending([%{one | request: "Another"}], passed) == [%{one | request: "Another"}]
    # As it comes back from the file
    assert passed |> Jason.encode!() |> Jason.decode!() == passed
  end

  test "what stops passing runs again" do
    one = job("flow_cart")
    passed = Bench.passed(%{}, [one], [%{job: one.id, verdict: :right}])
    assert Bench.passed(passed, [one], [%{job: one.id, verdict: :wrong}]) == %{}
  end

  test "the report has a line for each job and each kind" do
    result = %{job: "a", kind: :flow, verdict: :right, problems: [], artifact: nil, calls: 2}
    usage = %{input_tokens: 10, output_tokens: 5, cost_micros: 2_000, seconds: 3.0}
    one = Map.merge(result, usage)

    report = Bench.report([one, %{one | verdict: :wrong}])
    assert report =~ "| a | 1/2 | 1 | 0 | 2.0 | 15 | $0.0020 | 3 |"
    assert report =~ "| **flow** | 1/2 |"
  end
end
