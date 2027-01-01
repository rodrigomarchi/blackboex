defmodule Blackboex.Agent.ExamplesTest do
  use ExUnit.Case, async: true

  alias Blackboex.Agent.Examples
  alias Blackboex.Testing.TestRunner

  @moduletag :unit

  @example %{
    "name" => "normal",
    "call" => "handle",
    "input" => %{"weight" => 5},
    "expected" => %{"price" => 25}
  }

  defp read(examples, type \\ "computation"),
    do: Examples.read(Jason.encode!(%{assumptions: ["a"], examples: examples}), type)

  defp run(examples, code, type \\ "computation") do
    {:ok, %{examples: examples}} = read(examples, type)
    [tests] = Examples.add_to([], examples)
    {:ok, results} = TestRunner.run_files([tests], [%{path: "/src/handler.ex", content: code}])
    results
  end

  describe "read/2" do
    test "reads the block of an answer" do
      answer = "Here:\n```json\n#{Jason.encode!(%{assumptions: [], examples: [@example]})}\n```"

      assert {:ok, %{assumptions: [], examples: [%{name: "normal"}]}} =
               Examples.read(answer, "computation")
    end

    test "reads the answer to a question, and never one that comes with examples" do
      assert Examples.read(~s({"answer": "It costs 14."}), "computation") ==
               {:ok, %{answer: "It costs 14."}}

      assert {:ok, %{examples: [_one]}} =
               %{answer: "Yes", examples: [@example]}
               |> Jason.encode!()
               |> Examples.read("computation")

      assert {:error, _problem} = Examples.read(~s({"answer": ""}), "computation")
    end

    test "says to the model what is wrong" do
      for {examples, problem} <- [
            {[], "at least one"},
            {[Map.delete(@example, "input")], "input"},
            {[%{@example | "expected" => 1}], "expected"},
            {[%{@example | "call" => "handle_list"}], "handle"},
            {[@example, @example], "same name"}
          ] do
        assert {:error, said} = read(examples)
        assert said =~ problem
      end

      assert {:error, "This is not valid JSON" <> _} = Examples.read("{", "computation")
    end

    test "a CRUD says who it is about" do
      get = %{"name" => "one", "call" => "handle_get", "input" => %{}, "expected" => %{}}
      assert {:error, problem} = read([get], "crud")
      assert problem =~ "id"
      assert {:ok, _} = read([Map.put(get, "id", "7")], "crud")
      assert {:error, _} = read([Map.put(get, "id", %{"row" => 0})], "crud")
    end
  end

  describe "the tests" do
    test "compares the fields that the example has, and numbers with some tolerance" do
      code = "def handle(%{\"weight\" => w}), do: %{price: w * 5 + 0.0001, other: 1}"
      assert [%{status: "passed"}] = run([@example], code)
    end

    test "a failure shows the whole answer" do
      assert [%{status: "failed", error: error}] =
               run([@example], "def handle(_), do: %{price: 1, more: [2]}")

      assert error =~ ~s("price" => 25)
      assert error =~ ~s("more" => [2])
    end

    test "null is a field that is not there, and * is any value" do
      example = %{@example | "expected" => %{"price" => nil, "error" => "*"}}
      assert [%{status: "passed"}] = run([example], ~s|def handle(_), do: %{error: "no"}|)
      assert [%{status: "failed"}] = run([example], "def handle(_), do: %{}")
    end

    test "lists compare each item, and an empty list is not a missing one" do
      example = %{@example | "expected" => %{"rows" => [%{"a" => 1}, %{"a" => 2}]}}

      assert [%{status: "passed"}] =
               run([example], "def handle(_), do: %{rows: [%{a: 1, b: 3}, %{a: 2}]}")

      assert [%{status: "failed"}] = run([example], "def handle(_), do: %{rows: [%{a: 1}]}")
    end

    test "has env vars and rows of tables" do
      row = %{"table" => "people", "values" => %{"name" => "Ana"}}

      example = %{
        "name" => "one",
        "call" => "handle_get",
        "id" => %{"row" => 0},
        "env" => %{"CITY" => "Rio"},
        "rows" => [row],
        "input" => %{},
        "expected" => %{"name" => "Ana", "city" => "Rio"}
      }

      code = """
      def handle_get(id, _params), do: %{name: table_get("people", id)["name"], city: env("CITY")}
      """

      assert [%{status: "passed"}] = run([example], code, "crud")
    end

    test "text of the model is never code" do
      example = %{
        @example
        | "name" => ~S|a" do raise "#{1}|,
          "input" => %{"weight" => "\#{File.cwd!()}"}
      }

      assert [%{name: ~S|a" do raise "#{1}|, status: "failed"}] =
               run([example], "def handle(p), do: p")
    end
  end

  describe "add_to/2" do
    defp named(name), do: shown(name, %{"price" => 25}, %{id: nil, env: %{}, rows: []})

    test "never changes the file of a person" do
      mine = %{path: "/test/handler_test.ex", content: "# mine", file_type: "test"}
      assert [^mine, %{path: "/test/examples_test.ex"}] = Examples.add_to([mine], [named("a")])
    end

    test "uses the file of the last run, without a name two times" do
      tests = Examples.add_to([], [named("a"), named(~s(say "hi"))])

      other = fn name -> %{named(name) | input: %{"x" => 2}} end
      again = Examples.own_names([other.("a"), other.(~s(say "hi")), other.("b")], tests)
      assert Enum.map(again, & &1.name) == ["a (2)", ~s{say "hi" (2)}, "b"]

      assert [%{path: "/test/handler_test.ex", content: code}] = Examples.add_to(tests, again)
      assert code == code |> Code.format_string!() |> IO.iodata_to_binary() |> Kernel.<>("\n")
      assert length(Regex.scan(~r/^  test /m, code)) == 5
      assert length(Regex.scan(~r/defp assert_answer/, code)) == 1
    end

    test "does not write again an example that is already a test" do
      tests = Examples.add_to([], [named("a")])
      assert Examples.add_to(tests, [named("other name")]) == tests
    end
  end

  describe "to_markdown/1" do
    defp shown(name, expected, more \\ %{}) do
      Map.merge(%{name: name, call: "handle", input: %{"x" => 1}, expected: expected}, more)
    end

    test "shows the first ones whose answer is all written" do
      docs =
        Examples.to_markdown([
          shown("refused", %{"error" => "*"}),
          shown("one", %{"y" => 2}),
          shown("list", %{"items" => []}, %{call: "handle_list", input: %{}}),
          shown("no field", %{"y" => nil}),
          shown("three", %{"y" => 6}),
          shown("four", %{"y" => 8})
        ])

      for name <- ["one", "list", "three"], do: assert(docs =~ "**#{name}**")
      for name <- ["refused", "no field", "four"], do: refute(docs =~ name)
      assert docs =~ "`POST /` with"
      assert docs =~ "`GET /` answers"
    end

    test "gives nothing when there is none" do
      assert Examples.to_markdown([shown("refused", %{"error" => "*"})]) == nil
    end
  end

  describe "sample/1" do
    test "is the first one with a request and its whole answer" do
      assert Examples.sample([
               shown("refused", %{"error" => "*"}),
               shown("list", %{"items" => []}, %{call: "handle_list"}),
               shown("nothing", %{"y" => 0}, %{input: %{}}),
               shown("one", %{"y" => 2})
             ]) == %{example_request: %{"x" => 1}, example_response: %{"y" => 2}}

      assert Examples.sample([shown("refused", %{"error" => "*"})]) == %{}
    end
  end

  describe "decide/2" do
    setup do
      {:ok, %{examples: examples}} = read([@example, %{@example | "name" => "other"}])
      %{examples: examples}
    end

    defp verdict(examples, verdicts),
      do: Examples.decide(Jason.encode!(%{verdicts: verdicts}), examples)

    test "an example that is right stays", %{examples: examples} do
      assert {:ok, ^examples, [note]} =
               verdict(examples, [%{name: "normal", right: true, why: "the request says so"}])

      assert note =~ "normal"
      assert note =~ "the request says so"
    end

    test "a wrong one gets the right answer, or goes out", %{examples: examples} do
      assert {:ok, [%{expected: %{"price" => 9}}, _other], _} =
               verdict(examples, [
                 %{name: "normal", right: false, expected: %{price: 9}, why: "x"}
               ])

      assert {:ok, [%{name: "other"}], _} =
               verdict(examples, [%{name: "normal", right: false, expected: nil, why: "x"}])
    end

    test "one always stays", %{examples: [one | _]} do
      assert {:ok, [^one], _} = verdict([one], [%{name: "normal", right: false, why: "x"}])
    end

    test "an answer that cannot be read is a problem", %{examples: examples} do
      assert {:error, _} = Examples.decide("what", examples)
      assert {:error, _} = verdict(examples, [%{name: "nobody"}])
    end
  end
end
