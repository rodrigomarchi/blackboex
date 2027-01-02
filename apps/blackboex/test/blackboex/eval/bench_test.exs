defmodule Blackboex.Eval.BenchTest do
  use Blackboex.DataCase, async: false

  import Mox

  alias Blackboex.Eval.Bench
  alias Blackboex.Eval.Bench.Job
  alias Blackboex.Eval.Bench.Jobs
  alias Blackboex.Flows
  alias Blackboex.LLM.ClientMock
  alias Blackboex.Samples.FlowTemplates.LeadScoring
  alias Blackboex.Tables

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

  test "the tables of a job are in the project only while it runs", ctx do
    test = self()

    stub(ClientMock, :stream_text, fn prompt, opts ->
      send(test, {:asked, inspect(prompt, limit: :infinity, printable_limit: :infinity)})
      text = flow_or_examples(opts, "~~~json\n{", @lead)
      {:ok, stream_response_fixture(text, %{input_tokens: 10, output_tokens: 5})}
    end)

    Bench.run_job(job("flow_reserve_stock"), ctx.project, ctx.user.id)
    assert_received {:asked, prompt}
    assert prompt =~ "Bench stock"
    assert Tables.list(ctx.project.id) == []
  end

  # A wrong check would cost calls to find a problem that does not exist
  test "the hidden tests of an API pass with a right answer" do
    points = """
    def handle(%{"action" => "balance", "customer" => name}), do: %{customer: name, points: now(name)}

    def handle(%{"action" => action, "customer" => name, "points" => points})
        when action in ["add", "spend"] and is_integer(points) and points > 0 do
      left = if action == "add", do: now(name) + points, else: now(name) - points
      if left < 0, do: %{error: "not enough"}, else: save(name, left)
    end

    def handle(_params), do: %{error: "wrong"}

    defp row(name), do: List.first(table_find("bench-points", %{"customer" => name}))
    defp now(name), do: if(row = row(name), do: row["points"], else: 0)

    defp save(name, points) do
      case row(name) do
        nil -> table_insert("bench-points", %{"customer" => name, "points" => points})
        row -> table_update("bench-points", row["id"], %{"points" => points})
      end

      %{customer: name, points: points}
    end
    """

    rental = """
    def handle(%{"taken_at" => from, "returned_at" => to}) do
      with {:ok, from} <- NaiveDateTime.from_iso8601(from <> ":00"),
           {:ok, to} <- NaiveDateTime.from_iso8601(to <> ":00"),
           hours when hours > 0 <- NaiveDateTime.diff(to, from) / 3600 do
        days = floor(hours / 24)
        price = days * 20 + min((hours - days * 24) * 5, 20)
        %{price: if(days >= 3, do: price * 0.9, else: price)}
      else
        _wrong -> %{error: "wrong"}
      end
    end
    """

    cart = """
    def handle(%{"items" => [_ | _] = items} = params) do
      case params["coupon"] do
        coupon when coupon in [nil, "TEN", "FREESHIP"] -> price(items, coupon)
        _other -> %{error: "coupon"}
      end
    end

    def handle(_params), do: %{error: "items is required"}

    defp price(items, coupon) do
      off = if coupon == "TEN", do: 0.1, else: 0
      subtotal = Enum.sum_by(items, &cost/1)
      discount = subtotal * off
      tax = items |> Enum.reject(&(&1["category"] == "book")) |> Enum.sum_by(&(cost(&1) * (1 - off) * 0.2))
      shipping = if coupon == "FREESHIP" or subtotal - discount >= 100, do: 0, else: 15

      %{subtotal: subtotal, discount: discount, tax: tax, shipping: shipping,
        total: subtotal - discount + tax + shipping,
        lines: Enum.map(items, &%{name: &1["name"], total: cost(&1)})}
    end

    defp cost(item), do: item["price"] * item["quantity"]
    """

    for {id, code} <- [api_points_table: points, api_open_rental: rental, api_large_change: cart] do
      source = [%{path: "/src/handler.ex", content: code}]
      assert {id, Bench.Grader.problems(job(to_string(id)), source, nil)} == {id, []}
    end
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
