defmodule Blackboex.Testing.SandboxCase do
  @moduledoc """
  Lightweight test case module that provides the `test` macro and assertions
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

  @spec __using__(keyword()) :: Macro.t()
  defmacro __using__(_opts) do
    # Here and not in the quote: `test/2` expands before the module body runs
    Module.register_attribute(__CALLER__.module, :sandbox_tests, accumulate: true)

    quote do
      import ExUnit.Assertions
      import Blackboex.Testing.SandboxCase, only: [test: 2, describe: 2]
      import Blackboex.CodeGen.HandlerRuntime, only: [put_env: 2], warn: false

      import Blackboex.CodeGen.HandlerTables,
        only: unquote(HandlerTables.functions()),
        warn: false

      @before_compile Blackboex.Testing.SandboxCase
    end
  end

  @doc "Defines `__sandbox_tests__/0`: the name and the function of each test, in order."
  @spec __before_compile__(Macro.Env.t()) :: Macro.t()
  defmacro __before_compile__(env) do
    tests = env.module |> Module.get_attribute(:sandbox_tests) |> Enum.reverse()

    quote do
      def __sandbox_tests__, do: unquote(tests)
    end
  end

  @doc """
  Defines a test function. Like ExUnit.Case.test/2 but without ExUnit registration.
  `__sandbox_tests__/0` of the module lists it.
  """
  @spec test(String.t(), keyword()) :: Macro.t()
  defmacro test(name, do: block) when is_binary(name) do
    count = __CALLER__.module |> Module.get_attribute(:sandbox_tests) |> length()

    if count == @max_tests, do: raise(ArgumentError, "a module can have at most 500 tests")

    fun_name = elem(@function_names, count)
    Module.put_attribute(__CALLER__.module, :sandbox_tests, {name, fun_name})

    quote do
      def unquote(fun_name)(_context) do
        unquote(block)
      end
    end
  end

  @doc """
  Groups tests under a description. Compatible with ExUnit.Case.describe/2.
  In sandbox mode, the block is simply executed (no ExUnit grouping needed).
  """
  @spec describe(String.t(), keyword()) :: Macro.t()
  defmacro describe(_message, do: block) do
    block
  end
end
