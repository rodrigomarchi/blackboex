defmodule Blackboex.Testing.SandboxCase do
  @moduledoc """
  Lightweight test case module that provides `test`, `setup`, `describe` and assertions
  without registering with ExUnit.Server. Used by TestRunner to compile
  user-generated test code without leaking modules into the global ExUnit runner.

  Code injection is prevented by the TestRunner's AST replacement step before
  compilation: `use ExUnit.Case` is replaced with `use Blackboex.Testing.SandboxCase`.
  """

  alias Blackboex.CodeGen.HandlerTables

  # Functions need atoms for names, and the VM never frees an atom. The tests use these ones,
  # so the names that users write stay strings.
  @max_tests 500
  @function_names List.to_tuple(for index <- 1..@max_tests, do: :"sandbox_test_#{index}")
  @max_setups 20
  @setup_names List.to_tuple(for index <- 1..@max_setups, do: :"sandbox_setup_#{index}")

  @typedoc "The name of a test, its function, and the ones that run before it."
  @type sandbox_test :: {String.t(), atom(), [atom()]}

  @spec __using__(keyword()) :: Macro.t()
  defmacro __using__(_opts) do
    # Here and not in the quote: `test/2` expands before the module body runs
    Module.register_attribute(__CALLER__.module, :sandbox_tests, accumulate: true)
    Module.register_attribute(__CALLER__.module, :sandbox_setups, accumulate: true)
    Module.put_attribute(__CALLER__.module, :sandbox_group, nil)

    quote do
      import ExUnit.Assertions

      import Blackboex.Testing.SandboxCase,
        only: [test: 2, test: 3, setup: 1, setup: 2, describe: 2, sandbox_group: 1],
        warn: false

      import Blackboex.CodeGen.HandlerRuntime, only: [put_env: 2], warn: false

      import Blackboex.CodeGen.HandlerTables,
        only: unquote(HandlerTables.functions()),
        warn: false

      @before_compile Blackboex.Testing.SandboxCase
    end
  end

  @doc "Defines `__sandbox_tests__/0`: a `t:sandbox_test/0` for each test, in order."
  @spec __before_compile__(Macro.Env.t()) :: Macro.t()
  defmacro __before_compile__(env) do
    setups = env.module |> Module.get_attribute(:sandbox_setups) |> Enum.reverse()

    tests =
      for {name, function, group} <- Module.get_attribute(env.module, :sandbox_tests) do
        {name, function, for({setup, of} <- setups, of in [nil, group], do: setup)}
      end

    quote do
      def __sandbox_tests__, do: unquote(tests |> Enum.reverse() |> Macro.escape())
    end
  end

  @doc """
  Defines a test function. Like ExUnit.Case.test/3 but without ExUnit registration.
  `__sandbox_tests__/0` of the module lists it. The context has what the setups returned.
  """
  @spec test(String.t(), Macro.t(), keyword()) :: Macro.t()
  defmacro test(name, context \\ quote(do: _context), do: block) when is_binary(name) do
    define(__CALLER__.module, :sandbox_tests, @function_names, context, block, &{name, &1, &2})
  end

  @doc "Runs before each test, or each one of its `describe`. Like ExUnit.Callbacks.setup/2."
  @spec setup(Macro.t(), keyword()) :: Macro.t()
  defmacro setup(context \\ quote(do: _context), do: block) do
    define(__CALLER__.module, :sandbox_setups, @setup_names, context, block, &{&1, &2})
  end

  defp define(module, kind, names, context, block, entry) do
    count = module |> Module.get_attribute(kind) |> length()

    if count == tuple_size(names),
      do: raise(ArgumentError, "a module can have at most #{count} #{what(kind)}")

    function = elem(names, count)

    Module.put_attribute(
      module,
      kind,
      entry.(function, Module.get_attribute(module, :sandbox_group))
    )

    quote do
      def unquote(function)(unquote(context)), do: unquote(block)
    end
  end

  defp what(:sandbox_tests), do: "tests"
  defp what(:sandbox_setups), do: "setups"

  @doc "Groups tests under a description. Compatible with ExUnit.Case.describe/2."
  @spec describe(String.t(), keyword()) :: Macro.t()
  defmacro describe(message, do: block) do
    quote do
      sandbox_group(unquote(message))
      unquote(block)
      sandbox_group(nil)
    end
  end

  @doc false
  @spec sandbox_group(String.t() | nil) :: Macro.t()
  defmacro sandbox_group(message) do
    Module.put_attribute(__CALLER__.module, :sandbox_group, message)
    nil
  end
end
