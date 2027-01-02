defmodule Blackboex.Playgrounds.ExecutorTest do
  use Blackboex.DataCase, async: false

  alias Blackboex.Playgrounds.Executor

  describe "execute/1 basic execution" do
    test "executes simple expression" do
      assert {:ok, "3"} = Executor.execute("1 + 2")
    end

    test "executes multi-line code" do
      code = """
      x = 10
      y = 20
      x + y
      """

      assert {:ok, "30"} = Executor.execute(code)
    end

    test "money has two decimals with Decimal" do
      code = "IO.puts(Decimal.from_float(620.5) |> Decimal.round(2))"

      assert {:ok, output} = Executor.execute(code)
      assert output =~ "620.50"
    end

    test "returns error for syntax errors" do
      assert {:error, _msg} = Executor.execute("def foo(")
    end

    test "returns error for runtime exceptions" do
      assert {:error, _msg} = Executor.execute("raise \"boom\"")
    end

    test "an error says its line, and keeps what the code printed before it" do
      code = """
      add = fn total -> total + 1 end
      IO.puts("first")

      Enum.map([nil], add)
      """

      assert {:error, message} = Executor.execute(code)
      assert message =~ "bad argument in arithmetic expression (line 1)"
      assert message =~ "Printed before the error:\nfirst"
    end

    test "handles timeout" do
      Application.put_env(:blackboex, Executor, timeout_ms: 50)
      on_exit(fn -> Application.delete_env(:blackboex, Executor) end)

      assert Executor.execute("Enum.each(Stream.cycle([1]), & &1)") ==
               {:error, "Stopped after 50ms, the time limit"}
    end
  end

  describe "tables" do
    setup [:create_user_and_org, :create_project, :create_table]

    test "the code reads and writes the tables of its project only", ctx do
      row_fixture(ctx.table, %{"name" => "Ana"})
      code = ~s{table_find("#{ctx.table.slug}") |> Enum.map(& &1["name"])}

      assert {:ok, output} = Executor.execute(code, ctx.user.id, ctx.project.id)
      assert output =~ "Ana"

      other = project_fixture(%{user: ctx.user, org: ctx.org})
      assert {:error, reason} = Executor.execute(code, ctx.user.id, other.id)
      assert reason =~ "no table"
    end
  end

  describe "what the compiler says" do
    test "a run that cannot compile says what and where" do
      assert {:error, message} = Executor.execute("x = 1\nx + total")
      assert message =~ "total"
      assert message =~ "line 2"
      refute message =~ "errors have been logged"
    end

    test "the check finds functions that do not exist, and nothing runs" do
      assert {:error, message} = Executor.check("IO.puts(1)\nEnum.total([1, 2])")
      assert message =~ "Enum.total/1"
      assert message =~ "line 2"
      assert :ok = Executor.check("raise env[\"NAME\"]")
      assert :ok = Executor.check("alias Blackboex.Playgrounds.Http\nHttp.get(\"https://a.com\")")
    end
  end

  describe "rehearse/1" do
    test "runs the code that reaches nothing outside, and says how it stopped" do
      assert Executor.rehearse("IO.puts(1 + 1)") == :ok
      assert {:error, error} = Executor.rehearse("x = %{a: 1}\nMap.fetch!(x, :b)")
      assert error =~ "key :b not found"
      assert error =~ "line 2"
    end

    test "never runs the code that reaches something" do
      for code <- [
            ~s|Blackboex.Playgrounds.Http.get("https://example.com")|,
            ~s|alias Blackboex.Playgrounds.Api\nApi.call_flow("x", %{})|,
            ~s|table_insert("Orders", %{"a" => 1})|,
            ~s|"Orders" \|> table_find(%{})|,
            ~s|Map.fetch!(env, "KEY")|
          ],
          do: assert(Executor.rehearse(code) == :outside)
    end
  end

  describe "execute/1 security — blocked modules" do
    test "blocks System module via AST validator" do
      assert {:error, msg} = Executor.execute("System.cmd(\"ls\", [])")
      assert msg =~ "blocked" or msg =~ "not allowed"
    end

    test "blocks File module" do
      assert {:error, msg} = Executor.execute("File.read(\"/etc/hosts\")")
      assert msg =~ "blocked" or msg =~ "not allowed"
    end

    test "blocks Code module" do
      assert {:error, msg} = Executor.execute("Code.eval_string(\"1+1\")")
      assert msg =~ "blocked" or msg =~ "not allowed"
    end
  end

  describe "execute/1 security — sandbox bypass prevention" do
    test "blocks dynamic module construction via atom" do
      code = ~S'mod = :"Elixir.System"; mod.cmd("whoami", [])'
      assert {:error, msg} = Executor.execute(code)
      assert msg =~ "not allowed" or msg =~ "dynamic" or msg =~ "blocked"
    end

    test "blocks Function.capture bypass" do
      code = ~S'Function.capture(:"Elixir.File", :read, 1)'
      assert {:error, msg} = Executor.execute(code)
      assert msg =~ "not allowed" or msg =~ "Function.capture"
    end

    test "blocks defmodule to prevent namespace pollution" do
      code = "defmodule Foo do; def bar, do: :ok; end"
      assert {:error, msg} = Executor.execute(code)
      assert msg =~ "defmodule" or msg =~ "not allowed"
    end

    test "blocks Erlang module calls" do
      code = ":os.cmd(~c\"whoami\")"
      assert {:error, msg} = Executor.execute(code)
      assert msg =~ "not allowed" or msg =~ "blocked" or msg =~ "Erlang"
    end
  end

  describe "execute/1 IO capture" do
    test "captures IO.puts output" do
      code = ~S[IO.puts("hello world")]
      assert {:ok, output} = Executor.execute(code)
      assert output =~ "hello world"
    end

    test "the :ok of IO.puts is not part of what the code printed" do
      assert {:ok, "hello"} = Executor.execute(~S[IO.puts("hello")])
      assert {:ok, ":ok"} = Executor.execute(":ok")
    end

    test "captures IO.puts and returns result" do
      code = """
      IO.puts("side effect")
      1 + 2
      """

      assert {:ok, output} = Executor.execute(code)
      assert output =~ "side effect"
      assert output =~ "3"
    end

    test "captures IO.inspect output" do
      code = ~S[IO.inspect(%{a: 1, b: 2})]
      assert {:ok, output} = Executor.execute(code)
      assert output =~ "a:"
    end
  end

  describe "execute/1 allowed operations" do
    test "allows Enum operations" do
      assert {:ok, "[2, 4, 6]"} = Executor.execute("Enum.map([1,2,3], & &1 * 2)")
    end

    test "allows String operations" do
      assert {:ok, "\"HELLO\""} = Executor.execute("String.upcase(\"hello\")")
    end

    test "allows Map operations" do
      assert {:ok, _} = Executor.execute("Map.put(%{}, :key, :value)")
    end

    test "allows basic arithmetic and data structures" do
      assert {:ok, _} = Executor.execute("[1, 2, 3] |> Enum.sum()")
    end

    test "keeps playground-specific helper modules allowed" do
      assert {:ok, output} = Executor.execute("Blackboex.Playgrounds.Http")
      assert output =~ "Blackboex.Playgrounds.Http"
    end
  end

  describe "execute/3 env bindings" do
    setup do
      {_user, org} = user_and_org_fixture()
      project = Blackboex.Projects.get_default_project(org.id)
      %{org: org, project: project}
    end

    test "env is bound as a map and user code can read values", %{org: org, project: project} do
      project_env_var_fixture(%{
        organization_id: org.id,
        project_id: project.id,
        name: "API_URL",
        value: "https://example.com"
      })

      code = ~s|String.upcase(env["API_URL"])|
      assert {:ok, ~s("HTTPS://EXAMPLE.COM")} = Executor.execute(code, "user-1", project.id)

      # The output is saved, so the value itself does not go in it
      code = ~s|IO.puts(env["API_URL"])\nenv["API_URL"]|

      assert {:ok, ~s({{env.API_URL}}\n"{{env.API_URL}}")} =
               Executor.execute(code, "user-1", project.id)

      assert {:error, "{{env.API_URL}}" <> _} =
               Executor.execute(~s|raise env["API_URL"]|, "user-1", project.id)
    end

    test "env lookup of missing key returns nil", %{project: project} do
      assert {:ok, "nil"} =
               Executor.execute(~s|env["MISSING"]|, "user-1", project.id)
    end

    test "no project_id → env binding is an empty map" do
      assert {:ok, "0"} = Executor.execute("map_size(env)", "user-2", nil)
    end

    test "execute/2 runs without env vars" do
      assert {:ok, "0"} = Executor.execute("map_size(env)", "user-3")
    end

    test "env updates are visible to subsequent executions", %{org: org, project: project} do
      var =
        project_env_var_fixture(%{
          organization_id: org.id,
          project_id: project.id,
          name: "DYNAMIC",
          value: "v1"
        })

      assert {:ok, ~s("v1")} =
               Executor.execute(~s|env["DYNAMIC"]|, "user-4", project.id)

      {:ok, _updated} = Blackboex.ProjectEnvVars.update(var, %{value: "v2"})

      assert {:ok, ~s("v2")} =
               Executor.execute(~s|env["DYNAMIC"]|, "user-4", project.id)
    end

    test "security: System.get_env/1 is still blocked regardless of env binding", %{
      project: project
    } do
      assert {:error, msg} =
               Executor.execute(~s|System.get_env("HOME")|, "user-5", project.id)

      assert msg =~ "not allowed" or msg =~ "blocked" or msg =~ "System"
    end
  end
end
