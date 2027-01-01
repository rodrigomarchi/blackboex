defmodule Blackboex.Testing.TestRunnerTest do
  use ExUnit.Case, async: false

  @moduletag :unit
  @moduletag :capture_log

  alias Blackboex.Testing.TestRunner

  @passing_test_code """
  defmodule BlackboexRunnerTest.Passing do
    use ExUnit.Case, async: false

    test "one plus one" do
      assert 1 + 1 == 2
    end

    test "string concatenation" do
      assert "hello" <> " " <> "world" == "hello world"
    end
  end
  """

  @failing_test_code """
  defmodule BlackboexRunnerTest.Failing do
    use ExUnit.Case, async: false

    test "passes" do
      assert true
    end

    test "fails" do
      assert 1 == 2
    end
  end
  """

  @syntax_error_code """
  defmodule BlackboexRunnerTest.Broken do
    use ExUnit.Case
    test "broken" do
      assert 1 ==
    end
  end
  """

  describe "run/2" do
    test "valid passing tests return results" do
      assert {:ok, results} = TestRunner.run(@passing_test_code)
      assert is_list(results)
      assert length(results) == 2
      assert Enum.all?(results, fn r -> r.status == "passed" end)
    end

    test "failing tests captured in results" do
      assert {:ok, results} = TestRunner.run(@failing_test_code)
      assert length(results) == 2

      passed = Enum.filter(results, fn r -> r.status == "passed" end)
      failed = Enum.filter(results, fn r -> r.status == "failed" end)

      assert length(passed) == 1
      assert length(failed) == 1

      [fail_result] = failed
      assert fail_result.error != nil
    end

    test "syntax error returns compile_error" do
      assert {:error, :compile_error, message} = TestRunner.run(@syntax_error_code)
      assert is_binary(message)
    end

    test "the error of the compiler says the cause and the line, and is the same in each run" do
      code = """
      defmodule HandlerTest do
        use ExUnit.Case

        test "one" do
          assert nothing_like_it(1)
        end
      end
      """

      assert {:error, :compile_error, message} = TestRunner.run(code)
      assert message =~ "undefined function nothing_like_it/1"
      assert message =~ "assert nothing_like_it(1)"
      assert {:error, :compile_error, ^message} = TestRunner.run(code)
    end

    test "timeout returns error" do
      timeout_code = """
      defmodule BlackboexRunnerTest.Timeout do
        use ExUnit.Case, async: false

        test "hangs forever" do
          :timer.sleep(:infinity)
        end
      end
      """

      assert {:error, :timeout} = TestRunner.run(timeout_code, timeout: 50)
    end

    test "results include test names and duration" do
      assert {:ok, results} = TestRunner.run(@passing_test_code)

      for result <- results do
        assert is_binary(result.name)
        assert is_integer(result.duration_ms)
        assert result.duration_ms >= 0
      end
    end

    test "empty module with no tests returns compile error" do
      empty_code = """
      defmodule BlackboexRunnerTest.Empty do
        use ExUnit.Case, async: false
      end
      """

      assert {:error, :compile_error, message} = TestRunner.run(empty_code)
      assert message =~ "No test functions"
    end

    test "error messages are truncated" do
      long_error_code = """
      defmodule BlackboexRunnerTest.LongError do
        use ExUnit.Case, async: false

        test "raises long error" do
          raise String.duplicate("x", 1000)
        end
      end
      """

      assert {:ok, [result]} = TestRunner.run(long_error_code)
      assert result.status == "failed"
      assert byte_size(result.error) <= 503
    end
  end

  describe "run_files/3" do
    test "aliases nested multi-file helper modules inside Handler" do
      source_files = [
        %{
          path: "/src/handler.ex",
          content: """
          def handle(params) do
            changeset = Request.changeset(params)

            if changeset.valid? do
              %{result: Helpers.double(params["x"])}
            else
              %{error: "invalid"}
            end
          end
          """
        },
        %{
          path: "/src/request_schema.ex",
          content: """
          defmodule Request do
            use Blackboex.Schema

            embedded_schema do
              field :x, :integer
            end

            def changeset(params) do
              %__MODULE__{}
              |> cast(params, [:x])
              |> validate_required([:x])
            end
          end
          """
        },
        %{
          path: "/src/helpers.ex",
          content: """
          defmodule Helpers do
            def double(value), do: value * 2
          end
          """
        }
      ]

      test_files = [
        %{
          path: "/test/handler_test.ex",
          content: """
          defmodule HandlerTest do
            use ExUnit.Case, async: false

            test "calls nested request and helper modules" do
              assert Handler.handle(%{"x" => 5}) == %{result: 10}
              assert Handler.Request.changeset(%{"x" => 5}).valid?
            end
          end
          """
        }
      ]

      assert {:ok, [%{status: "passed"}]} = TestRunner.run_files(test_files, source_files)
    end
  end

  describe "env vars" do
    test "a test sets the env vars it needs and does not affect the next one" do
      handler = ~s|def handle(_params), do: %{token: env("TOKEN")}|

      code = """
      defmodule HandlerTest do
        use ExUnit.Case

        test "a set" do
          put_env("TOKEN", "abc")
          assert Handler.handle(%{}) == %{token: "abc"}
        end

        test "b not set" do
          assert Handler.handle(%{}) == %{token: nil}
        end
      end
      """

      assert {:ok, results} = TestRunner.run(code, handler_code: handler)
      assert Enum.map(results, & &1.status) == ["passed", "passed"]
    end
  end

  test "the files of an API know each other" do
    files = [
      %{
        path: "/src/handler.ex",
        content:
          "def handle(params), do: Request.changeset(params).changes.busy |> hd() |> Times.of()"
      },
      %{
        path: "/src/request_schema.ex",
        content: """
        defmodule Busy do
          use Blackboex.Schema

          embedded_schema do
            field :from, :string
          end

          def changeset(struct, params),
            do: struct |> cast(params, [:from]) |> validate_change(:from, &Times.check/2)
        end

        defmodule Request do
          use Blackboex.Schema

          embedded_schema do
            embeds_many :busy, Busy
          end

          def changeset(params), do: %__MODULE__{} |> cast(params, []) |> cast_embed(:busy)
        end
        """
      },
      %{
        path: "/src/times.ex",
        content: """
        defmodule Times do
          def check(_field, _time), do: []
          def of(busy), do: Times.Zone.add(busy.changes.from)
        end

        defmodule Times.Zone do
          def add(time), do: %{time: time}
        end
        """
      }
    ]

    code = """
    defmodule HandlerTest do
      use ExUnit.Case

      test "answers" do
        assert Handler.handle(%{"busy" => [%{"from" => "09:00"}]}) == %{time: "09:00"}
      end
    end
    """

    assert {:ok, [%{status: "passed", error: nil}]} =
             TestRunner.run_files([%{path: "/test/a.ex", content: code}], files)
  end

  describe "setup" do
    test "runs before each test, and gives it what it returns" do
      code = """
      defmodule HandlerTest do
        use ExUnit.Case

        setup do
          {:ok, row} = table_insert("people", %{"name" => "Ana"})
          %{row: row}
        end

        setup %{row: row} do
          [id: row["id"]]
        end

        test "one", %{row: row, id: id} do
          assert table_get("people", id) == row
        end

        describe "with more" do
          setup do
            table_insert("people", %{"name" => "Bia"})
            :ok
          end

          test "two" do
            assert length(table_find("people", %{})) == 2
          end
        end

        test "three" do
          assert length(table_find("people", %{})) == 1
        end
      end
      """

      assert {:ok, results} = TestRunner.run(code)

      assert Enum.map(results, &{&1.name, &1.error}) == [
               {"one", nil},
               {"two", nil},
               {"three", nil}
             ]
    end

    test "that fails is the failure of the test" do
      code = """
      defmodule HandlerTest do
        use ExUnit.Case
        setup do: raise("no data")
        test "one", do: assert(true)
      end
      """

      assert {:ok, [%{status: "failed", error: "no data"}]} = TestRunner.run(code)
    end
  end

  describe "tables" do
    test "are empty in each test, and behave like the ones of a project" do
      handler = """
      def handle(%{"name" => name}) do
        {:ok, row} = table_insert("people", %{name: name})
        {:ok, row} = table_update("people", row["id"], %{age: 3})
        ^row = table_get("people", row["id"])
        %{names: Enum.map(table_find("people", %{age: 3}, sort: "name"), & &1["name"])}
      end

      def handle(_params) do
        [row] = table_find("people")
        {:ok, _row} = table_delete("people", row["id"])
        %{gone: table_delete("people", row["id"]) == {:error, :not_found}}
      end
      """

      code = """
      defmodule HandlerTest do
        use ExUnit.Case

        test "a adds" do
          Handler.handle(%{"name" => "Bia"})
          assert Handler.handle(%{"name" => "Ana"}) == %{names: ["Ana", "Bia"]}
        end

        test "the test adds its own rows" do
          {:ok, _row} = table_insert("people", %{"name" => "Caio"})
          assert Handler.handle(%{}) == %{gone: true}
        end

        test "b starts empty" do
          assert Handler.handle(%{"name" => "Ana"}) == %{names: ["Ana"]}
          assert Handler.handle(%{}) == %{gone: true}
        end
      end
      """

      assert {:ok, results} = TestRunner.run(code, handler_code: handler)
      assert Enum.map(results, &{&1.status, &1.error}) == List.duplicate({"passed", nil}, 3)
    end
  end

  describe "security" do
    @valid_test """
    defmodule HandlerTest do
      use ExUnit.Case
      test "ok", do: assert(Handler.handle(%{}))
    end
    """

    test "rejects tests and handlers that use modules outside the allowlist" do
      test_code = String.replace(@valid_test, "Handler.handle(%{})", "System.get_env()")

      assert {:error, :compile_error, message} = TestRunner.run(test_code)
      assert message =~ "System is not allowed"

      assert {:error, :compile_error, message} =
               TestRunner.run(@valid_test,
                 handler_code: "def handle(_), do: Blackboex.Repo.all(1)"
               )

      assert message =~ "Blackboex.Repo is not allowed"
    end
  end

  describe "names of tests" do
    test "run in the order of the code, and may repeat" do
      code = """
      defmodule NamesTest do
        use ExUnit.Case

        test "second letter first" do
          assert 1 == 1
        end

        test "a" do
          assert 1 == 1
        end

        test "a" do
          assert 1 == 2
        end
      end
      """

      assert {:ok, results} = TestRunner.run(code)

      assert Enum.map(results, &{&1.name, &1.status}) ==
               [{"second letter first", "passed"}, {"a", "passed"}, {"a", "failed"}]
    end

    test "do not become atoms, which the VM never frees" do
      name = "unique #{System.unique_integer([:positive])}"

      code = """
      defmodule AtomTest do
        use ExUnit.Case

        test "#{name}" do
          assert 1 == 1
        end
      end
      """

      assert {:ok, [%{name: ^name}]} = TestRunner.run(code)
      assert_raise ArgumentError, fn -> String.to_existing_atom("test " <> name) end
      assert_raise ArgumentError, fn -> String.to_existing_atom(name) end
    end

    test "are limited in number" do
      tests = Enum.map_join(1..501, "\n", &"test \"t#{&1}\", do: assert(1 == 1)")
      code = "defmodule ManyTest do\n  use ExUnit.Case\n#{tests}\nend"

      assert {:error, :compile_error, message} = TestRunner.run(code)
      assert message =~ "at most 500 tests"
    end
  end

  test "the tests see the modules of the API with and without Handler, in many runs at once" do
    source = [
      %{path: "/src/handler.ex", content: "def handle(_), do: Price.now()"},
      %{path: "/src/price.ex", content: "defmodule Price do\n  def now, do: 1\nend"}
    ]

    test = """
    defmodule GeneratedAPITest do
      use ExUnit.Case

      test "price" do
        assert Price.now() == Handler.Price.now()
        assert Handler.handle(%{}) == 1
      end
    end
    """

    runs =
      for _run <- 1..8 do
        Task.async(fn -> TestRunner.run_files([%{path: "/test/a.ex", content: test}], source) end)
      end

    for run <- Task.await_many(runs, 30_000),
        do: assert({:ok, [%{name: "price", status: "passed"}]} = run)
  end
end
