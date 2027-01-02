defmodule Blackboex.CodeGen.UserCode do
  @moduledoc """
  The only place that parses, compiles and evaluates code written by users or by AI.

  This module does not decide what may run. Check the code with `CodeGen.ASTValidator`
  first, and give the AST that it returns to `compile/1` or `eval/3`.
  """

  # Atoms are never garbage collected, so one source can only bring a limited number
  @max_atoms 1000
  @too_many_atoms "too many unique atoms (limit: #{@max_atoms})"

  @doc "Parses code. A source with too many names is refused before it creates any atom."
  @spec parse(String.t()) :: {:ok, Macro.t()} | {:error, String.t()}
  def parse(code) when is_binary(code) do
    with :ok <- check_atoms(code) do
      case Code.string_to_quoted(code, columns: true) do
        {:ok, ast} -> {:ok, ast}
        {:error, reason} -> {:error, message(reason)}
      end
    end
  end

  @doc "Compiles a checked AST. Raises what the compiler raises."
  @spec compile(Macro.t()) :: [{module(), binary()}]
  def compile(ast) do
    # Request, Response and other short names repeat across APIs and tests
    previous = Code.get_compiler_option(:ignore_module_conflict)
    Code.put_compiler_option(:ignore_module_conflict, true)

    try do
      Code.compile_quoted(ast)
    after
      Code.put_compiler_option(:ignore_module_conflict, previous || false)
    end
  end

  @doc "Evaluates a checked AST and returns its value."
  @spec eval(Macro.t(), keyword(), Macro.Env.t() | keyword()) :: term()
  def eval(ast, bindings, env \\ []) do
    {result, _bindings} = Code.eval_quoted(ast, bindings, env)
    result
  end

  # The first pass keeps the names as text
  defp check_atoms(code) do
    table = :ets.new(:names, [:set, :private])

    encoder = fn name, _meta ->
      :ets.insert(table, {name})
      if :ets.info(table, :size) > @max_atoms, do: {:error, @too_many_atoms}, else: {:ok, name}
    end

    try do
      case Code.string_to_quoted(code, static_atoms_encoder: encoder, columns: true) do
        {:ok, _ast} -> :ok
        {:error, reason} -> {:error, message(reason)}
      end
    after
      :ets.delete(table)
    end
  end

  # The first pass has the names as text, and the parser shows a text as a binary
  defp message({meta, "syntax error before: ", token}) do
    near = token |> text() |> String.replace(~r/^<<"(.*)">>$/, "\\1")
    "syntax error near “#{near}”#{line(meta[:line])}"
  end

  # The parser returns some messages as `{before, after}` instead of a string
  defp message({meta, message, token}), do: "#{text(message)}#{text(token)}#{line(meta[:line])}"

  defp line(nil), do: ""
  defp line(number), do: " (line #{number})"

  defp text({before, rest}), do: "#{text(before)}#{text(rest)}"
  defp text(message), do: message
end
