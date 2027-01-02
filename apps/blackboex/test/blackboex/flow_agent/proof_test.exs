defmodule Blackboex.FlowAgent.ProofTest do
  use Blackboex.DataCase, async: true

  @moduletag :integration

  alias Blackboex.FlowAgent.Proof
  alias Blackboex.FlowExecutions.FlowExecution
  alias Blackboex.Quality
  alias Blackboex.Quality.Grader

  setup :create_user_and_org
  setup :create_flow

  defp example(attrs),
    do: Map.merge(%{name: "one", input: %{}, outside: %{}, expected: %{}, fails: false}, attrs)

  defp code(code), do: linear_definition([{"elixir_code", %{"code" => code}}])

  defp status(flow, definition, attrs) do
    [tried] = Proof.run(flow, definition, [example(attrs)])
    tried.status
  end

  describe "read/1" do
    test "takes the examples and the assumptions" do
      answer = ~s(```json
      {"assumptions": ["No taxes"], "examples": [
        {"name": "a", "input": {"n": 1}, "expected": {"total": 2}, "outside": {"n3": {"status": 200}}},
        {"name": "b", "input": {"n": -1}, "fails": true}]}
      ```)

      assert {:ok, %{assumptions: ["No taxes"], examples: [a, b]}} = Proof.read(answer)

      assert %{name: "a", expected: %{"total" => 2}, outside: %{"n3" => _}, fails: false} = a
      assert %{name: "b", fails: true} = b
    end

    test "says what is wrong" do
      for {answer, problem} <- [
            {"no json", "not valid JSON"},
            {~s({"examples": []}), ~s(needs "examples")},
            {~s({"examples": [{"input": {}}]}), "needs a name"},
            {~s({"examples": [{"name": "a", "input": {}}]}), "needs expected"},
            {~s({"examples": [{"name": "a", "input": 1, "expected": 1}]}), "input must be"},
            {~s({"examples": [{"name": "a", "input": {}, "expected": 1, "outside": []}]}),
             "outside must be"}
          ] do
        assert {:error, said} = Proof.read(answer)
        assert said =~ problem
      end
    end
  end

  describe "cases/1" do
    test "an example that passed is a test of quality, with what came", %{flow: flow} do
      definition =
        code(~S"""
        {%{"total" => 10 / 3, "who" => %{"vip" => true}, "say" => "You miss 400.5", "id" => "x1",
           "empty" => nil, "tags" => ["a", "b"], "lines" => [%{"sku" => "s1", "id" => "x2"}]}, state}
        """)

      expected = %{
        "total" => 3.33,
        "who" => %{"vip" => true},
        "say" => "*400.5*",
        "id" => "*",
        "empty" => nil,
        "missing" => nil,
        "tags" => ["a", "b"],
        "lines" => [%{"sku" => "s1", "id" => "*"}]
      }

      tried =
        Proof.run(flow, definition, [
          example(%{name: "good", input: %{"n" => 1}, outside: %{"n9" => 1}, expected: expected}),
          example(%{name: "other", expected: %{"total" => 9}}),
          example(%{name: "nothing to check", expected: %{"id" => "*"}})
        ])

      assert [%{"name" => "good", "input" => %{"n" => 1}, "answers" => %{"n9" => 1}} = kept] =
               Proof.cases(tried)

      assert Enum.sort_by(kept["checks"], & &1["field"]) == [
               %{"kind" => "equals", "field" => "empty", "value" => "null"},
               %{"kind" => "equals", "field" => "lines.0.sku", "value" => "s1"},
               %{"kind" => "has", "field" => "say", "value" => "400.5"},
               %{"kind" => "equals", "field" => "tags", "value" => ~s(["a","b"])},
               %{"kind" => "equals", "field" => "total", "value" => "#{10 / 3}"},
               %{"kind" => "equals", "field" => "who.vip", "value" => "true"}
             ]

      # The checks pass on the answer that they came from
      {:ok, test_case} = Quality.create_case(flow, kept, nil)
      answer = %{input: %{}, output: hd(tried).output, ran: MapSet.new()}
      assert {:ok, graded, 0} = Grader.grade(test_case.checks, answer, [])
      assert Enum.all?(graded, & &1.passed)
    end

    test "an answer that is not an object has one check, and one that fails has none", ctx do
      tried = Proof.run(ctx.flow, code("{42, state}"), [example(%{expected: 42})])
      assert [%{"checks" => [check]}] = Proof.cases(tried)
      assert check == %{"kind" => "equals", "field" => "", "value" => "42"}

      failed = example(%{fails: true, expected: nil})
      assert [] == ctx.flow |> Proof.run(code(~S|raise "no"|), [failed]) |> Proof.cases()
    end
  end

  describe "run/3" do
    test "compares what came with what was expected", %{flow: flow} do
      definition = code(~S|{%{"total" => input["n"] * 2, "say" => "You miss 400.5"}, state}|)
      input = %{"n" => 2}

      for {expected, status} <- [
            {%{"total" => 4.0}, :right},
            {%{"total" => 5}, :other},
            {%{"say" => "*"}, :right},
            {%{"say" => "*400*"}, :right},
            {%{"say" => "*500*"}, :other},
            {%{"error" => nil}, :right},
            {%{"total" => nil}, :other},
            {%{"missing" => "*"}, :other}
          ] do
        assert {expected, status(flow, definition, %{input: input, expected: expected})} ==
                 {expected, status}
      end
    end

    test "says what came, and what each step gave", %{flow: flow} do
      definition = code(~S|{%{"total" => 1}, state}|)
      assert [tried] = Proof.run(flow, definition, [example(%{expected: %{"total" => 2}})])
      assert tried.came == ~s({"total":1})
      assert tried.steps =~ "n2"
    end

    test "a flow that must fail", %{flow: flow} do
      assert :right == status(flow, code("raise \"no\""), %{fails: true})
      assert :other == status(flow, code("{1, state}"), %{fails: true})
      assert :other == status(flow, code("raise \"no\""), %{expected: "*"})
    end

    test "uses the answers of the outside, and never calls it", %{flow: flow} do
      definition =
        linear_definition([{"http_request", %{"method" => "GET", "url" => "http://x"}}])

      answer = %{"status" => 200, "body" => %{"rate" => 5}}

      assert :right ==
               status(flow, definition, %{
                 outside: %{"n2" => answer},
                 expected: %{"body" => %{"rate" => 5}}
               })

      # Without an answer nobody knows, and nothing stays waiting
      assert [%{status: :unknown}] = Proof.run(flow, definition, [example(%{expected: "*"})])
      refute Repo.exists?(from e in FlowExecution, where: e.status == "halted")
    end

    test "a read of a table gives the rows of the example", %{flow: flow} do
      definition =
        linear_definition([
          {"table", %{"table_id" => Ecto.UUID.generate(), "operation" => "find"}}
        ])

      rows = [%{"name" => "Ana"}]
      assert :right == status(flow, definition, %{outside: %{"n2" => rows}, expected: rows})
    end
  end

  test "describe/1 says what goes in and out, and never how it works" do
    definition =
      linear_definition(
        [
          {"elixir_code", %{"code" => "{secret_rule(input), state}"}},
          {"approval", %{"name" => "Ask the boss", "title" => "Ok?"}},
          {"ai",
           %{
             "name" => "Classify",
             "instructions" => "hidden rule",
             "answer_format" => "fields",
             "answer_fields" => [%{"name" => "team", "type" => "string"}]
           }}
        ],
        start: %{"payload_schema" => [%{"name" => "amount", "type" => "float"}]},
        end: %{
          "response_mapping" => [%{"response_field" => "status", "state_variable" => "s"}]
        }
      )

    text = Proof.describe(definition)

    for part <- ["amount", "status", "n3", "Ask the boss", "n4", "Classify", "team"],
        do: assert(text =~ part)

    for part <- ["secret_rule", "hidden rule"], do: refute(text =~ part)
  end
end
