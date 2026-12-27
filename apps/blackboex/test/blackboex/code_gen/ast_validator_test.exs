defmodule Blackboex.CodeGen.ASTValidatorTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.CodeGen.ASTValidator
  alias Blackboex.LLM.SecurityConfig

  describe "validate/1 with safe code" do
    test "accepts code using allowed modules (Enum, Map, String, List, Jason)" do
      code = """
      defmodule MyApi do
        def handle(params) do
          params
          |> Map.get("items", [])
          |> Enum.map(&String.upcase/1)
          |> List.flatten()
          |> Jason.encode!()
        end
      end
      """

      assert {:ok, _ast} = ASTValidator.validate(code)
    end

    test "accepts code using Keyword, Tuple, MapSet" do
      code = """
      defmodule MyApi do
        def handle(params) do
          opts = Keyword.merge([a: 1], [b: 2])
          set = MapSet.new([1, 2, 3])
          Tuple.to_list({opts, set})
        end
      end
      """

      assert {:ok, _ast} = ASTValidator.validate(code)
    end

    test "accepts code using Date, Time, DateTime, NaiveDateTime" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          now = DateTime.utc_now()
          date = Date.utc_today()
          time = Time.utc_now()
          naive = NaiveDateTime.utc_now()
          {now, date, time, naive}
        end
      end
      """

      assert {:ok, _ast} = ASTValidator.validate(code)
    end

    test "accepts code using Regex, URI, Access" do
      code = """
      defmodule MyApi do
        def handle(params) do
          uri = URI.parse("https://example.com")
          match = Regex.match?(~r/hello/, "hello world")
          val = Access.get(params, "key")
          {uri, match, val}
        end
      end
      """

      assert {:ok, _ast} = ASTValidator.validate(code)
    end

    test "accepts code using Integer, Float" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          Integer.to_string(42) <> " " <> Float.to_string(3.14)
        end
      end
      """

      assert {:ok, _ast} = ASTValidator.validate(code)
    end

    test "accepts pure functional code without module references" do
      code = """
      defmodule MyApi do
        def handle(params) do
          x = params["a"] + params["b"]
          %{result: x * 2}
        end
      end
      """

      assert {:ok, _ast} = ASTValidator.validate(code)
    end
  end

  describe "validate/1 rejects dangerous code" do
    test "rejects every prohibited Elixir module from SecurityConfig when directly referenced" do
      modules =
        SecurityConfig.prohibited_modules()
        |> Enum.reject(&String.starts_with?(&1, ":"))

      for module_name <- modules do
        code = """
        defmodule MyApi do
          def handle(_params) do
            #{module_name}.module_info()
          end
        end
        """

        assert {:error, reasons} = ASTValidator.validate(code),
               "#{module_name} from SecurityConfig was not rejected"

        assert Enum.any?(reasons, &String.contains?(&1, module_name)),
               "expected #{module_name} in #{inspect(reasons)}"
      end
    end

    test "rejects every prohibited Erlang module from SecurityConfig when directly called" do
      modules =
        SecurityConfig.prohibited_modules()
        |> Enum.filter(&String.starts_with?(&1, ":"))

      for ":" <> module_name <- modules do
        code = """
        defmodule MyApi do
          def handle(_params) do
            :#{module_name}.module_info()
          end
        end
        """

        assert {:error, reasons} = ASTValidator.validate(code),
               ":#{module_name} from SecurityConfig was not rejected"

        assert Enum.any?(reasons, &String.contains?(&1, ":#{module_name}")),
               "expected :#{module_name} in #{inspect(reasons)}"
      end
    end

    test "rejects File.read" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          File.read("/etc/passwd")
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "File"))
    end

    test "rejects System.cmd" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          System.cmd("ls", ["/"])
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "System"))
    end

    test "rejects :os.cmd" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          :os.cmd(~c"ls /")
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, ":os"))
    end

    test "rejects :erlang.open_port" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          :erlang.open_port({:spawn, "ls"}, [])
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, ":erlang"))
    end

    test "rejects Process.spawn" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          Process.spawn(fn -> :ok end, [])
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "Process"))
    end

    test "rejects Code.eval_string" do
      code = """
      defmodule MyApi do
        def handle(params) do
          Code.eval_string(params["code"])
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "Code"))
    end

    test "rejects send/2" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          send(self(), :hello)
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "send"))
    end

    test "rejects receive block" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          receive do
            msg -> msg
          end
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "receive"))
    end

    test "rejects import of dangerous module" do
      code = """
      defmodule MyApi do
        import File
        def handle(_params) do
          read("/etc/passwd")
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "File"))
    end

    test "rejects apply/3 with dynamic module" do
      code = """
      defmodule MyApi do
        def handle(params) do
          mod = params["module"]
          apply(mod, :run, [])
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "apply"))
    end

    test "rejects IO module" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          IO.puts("hello")
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "IO"))
    end

    test "rejects Module module" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          Module.create(Foo, quote(do: def(x, do: x)), __ENV__)
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "Module"))
    end

    test "rejects Node module" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          Node.list()
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "Node"))
    end

    test "rejects Application module" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          Application.get_all_env(:blackboex)
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "Application"))
    end

    test "rejects :ets module" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          :ets.new(:my_table, [:set])
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, ":ets"))
    end

    test "rejects :gen_tcp module" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          :gen_tcp.connect(~c"localhost", 80, [])
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, ":gen_tcp"))
    end

    test "rejects Port module" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          Port.open({:spawn, "ls"}, [])
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "Port"))
    end

    test "rejects prohibited Elixir modules referenced through quoted module atoms" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          :"Elixir.System".cmd("ls", [])
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "System"))
    end

    test "rejects prohibited Elixir module atoms before dynamic dispatch can use them" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          mod = :"Elixir.File"
          mod.read("/etc/passwd")
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "File"))
    end

    test "rejects Function.capture dynamic dispatch bypasses" do
      code = """
      defmodule MyApi do
        def handle(params) do
          fun = Function.capture(params["module"], :run, 0)
          fun.()
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "Function"))
    end
  end

  describe "validate/1 collects multiple violations" do
    test "returns all violations, not just the first" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          File.read("/etc/passwd")
          System.cmd("ls", ["/"])
          :os.cmd(~c"ls")
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert length(reasons) >= 3
    end
  end

  describe "validate/1 handles parse errors" do
    test "returns error for syntax errors" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          %{missing_closing_brace
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "parse"))
    end
  end

  describe "validate/1 blocks Kernel function bypasses" do
    test "rejects spawn/1" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          spawn(fn -> :ok end)
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "spawn"))
    end

    test "rejects spawn_link/1" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          spawn_link(fn -> :ok end)
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "spawn_link"))
    end

    test "rejects exit/1" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          exit(:kill)
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "exit"))
    end

    test "rejects throw/1" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          throw(:escape)
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "throw"))
    end

    test "rejects Kernel.send/2 (module-qualified bypass)" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          Kernel.send(self(), :hello)
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "send"))
    end

    test "rejects Kernel.apply/3 (module-qualified bypass)" do
      code = """
      defmodule MyApi do
        def handle(params) do
          Kernel.apply(params["mod"], :run, [])
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "apply"))
    end

    test "rejects Kernel.spawn/1 (module-qualified bypass)" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          Kernel.spawn(fn -> :ok end)
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "spawn"))
    end
  end

  describe "validate/1 blocks runtime module construction bypass" do
    test "rejects String.to_atom (can construct dangerous module atoms)" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          mod = String.to_atom("Elixir.File")
          mod.read("/etc/passwd")
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "String.to_atom"))
    end

    test "rejects String.to_existing_atom" do
      code = """
      defmodule MyApi do
        def handle(_params) do
          String.to_existing_atom("Elixir.System")
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "String.to_existing_atom"))
    end
  end

  describe "validate/1 blocks require of dangerous modules" do
    test "rejects require Code" do
      code = """
      defmodule MyApi do
        require Code
        def handle(_params), do: :ok
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "Code"))
    end
  end

  describe "validate/1 atom table protection" do
    test "rejects code with excessive unknown atoms" do
      # Generate code with many unique atoms to exhaust atom table (limit: 1000)
      atoms =
        1..1100
        |> Enum.map(fn i -> ":unique_atom_#{i}_#{:rand.uniform(999_999)}" end)
        |> Enum.join(", ")

      code = """
      defmodule MyApi do
        def handle(_params) do
          [#{atoms}]
        end
      end
      """

      assert {:error, reasons} = ASTValidator.validate(code)
      assert Enum.any?(reasons, &String.contains?(&1, "atom"))
    end
  end

  describe "validate/2 is an allowlist" do
    # Each one is a way out of the sandbox
    @escapes [
      ~S|Blackboex.Repo.query!("select 1")|,
      ~S|Blackboex.ProjectEnvVars.load_runtime_map("id")|,
      ~S|Phoenix.PubSub.broadcast(:a, "b", :c)|,
      ~S|:application.get_all_env(:blackboex)|,
      ~S|:init.stop()|,
      ~S|:crypto.engine_load("a", [], [])|,
      ~S|:timer.apply_after(1, :os, :cmd, [])|,
      ~S|(m = :os; m.cmd(~c"id"))|,
      ~S|(m = :os; m.getenv())|,
      ~S|(m = :os; &m.cmd/1)|,
      "(m = :os; ~c\"id\" |> m.cmd())",
      ~S|(f = &apply/3; f.(:os, :cmd, [~c"id"]))|,
      ~S|&spawn/1|,
      ~S|&String.to_atom/1|,
      ~S|:"Elixir.Blackboex.Repo"|,
      ~S|:"a#{1}"|,
      ~S|(alias :os, as: Foo; Foo.cmd(~c"id"))|,
      ~S|(alias Blackboex.Repo; Repo.all(1))|,
      ~S|(alias Blackboex.{Repo, Accounts}; Repo.all(1))|,
      ~S|(alias String, as: S; S.to_atom("a"))|,
      ~S|(if true, do: (alias Enum, as: System); System.halt())|,
      ~S|(import :os; cmd(~c"id"))|,
      ~S|(import String; to_atom("os"))|,
      ~S|(quote do: 1)|,
      ~S|binding()|,
      ~S|Elixir.System.halt()|
    ]

    for code <- @escapes do
      test "rejects #{code}" do
        assert {:error, [_ | _]} = ASTValidator.validate(unquote(code))
      end
    end

    @module_escapes [
      ~S|defmacro m, do: {{:., [], [:os, :getenv]}, [], []}|,
      ~S|defdelegate cmd(c), to: :os|,
      ~S|defimpl Jason.Encoder, for: Map, do: def(encode(_, _), do: "")|,
      ~S|@on_load :boot|,
      ~S|@after_compile {:os, :cmd}|,
      ~S|@compile {:parse_transform, :x}|,
      ~S|use GenServer|,
      ~S|defmodule Blackboex.Repo, do: nil|,
      ~S|defmodule Elixir.Foo, do: nil|,
      ~S|(def a, do: System.halt(); defmodule System, do: nil)|,
      ~S|defmodule :foo, do: nil|
    ]

    for code <- @module_escapes do
      test "rejects #{code} in a module" do
        assert {:error, [_ | _]} = ASTValidator.validate(unquote(code), inside_module: true)
      end
    end

    @valid [
      ~S|(alias Ecto.{Changeset, UUID}; {UUID.generate(), &Changeset.cast/3})|,
      ~S|(alias Ecto.Changeset, as: C; C.change(%{}))|,
      ~S|(defmodule Item, do: (def a, do: 1); Item.a())|,
      ~S|(defmodule Item, do: (def a, do: __MODULE__.b(); def b, do: %__MODULE__{}))|,
      ~S|(try do raise ArgumentError, "x" rescue e in [ArgumentError, KeyError] -> Exception.message(e) end)|,
      ~S|Base.encode16(:crypto.mac(:hmac, :sha256, "k", "d"))|,
      ~S|Enum.reduce([1], &Kernel.+/2)|,
      ~S|(send = 1; send + data.count + data.a.b)|,
      ~S|%{code: 200, file: :file, os: :os}|
    ]

    for code <- @valid do
      test "accepts #{code}" do
        assert {:ok, _ast} = ASTValidator.validate(unquote(code))
      end
    end

    test "names from other files and extra modules must be given" do
      assert {:error, _} = ASTValidator.validate("Helpers.run()")
      assert {:ok, _} = ASTValidator.validate("Helpers.run()", modules: ["Helpers"])
      assert {:error, _} = ASTValidator.validate("IO.puts(1)")
      assert {:ok, _} = ASTValidator.validate("IO.puts(1)", allowed_modules: ["IO"])
      assert {:error, _} = ASTValidator.validate("defmodule A, do: nil", defmodule: false)
    end
  end
end
