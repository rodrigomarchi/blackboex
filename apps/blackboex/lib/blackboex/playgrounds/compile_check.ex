defmodule Blackboex.Playgrounds.CompileCheck do
  @moduledoc """
  What the compiler says about the code of a playground, before anything runs.

  The code is compiled inside a function that nobody calls, so nothing of it happens.
  """

  alias Blackboex.CodeGen.UserCode

  @doc """
  The problems of a checked AST, each one with its line. `:errors` are the ones that stop any run, and
  `:all` has also the calls to functions that do not exist.
  """
  @spec problems(Macro.t(), String.t(), :errors | :all) :: [String.t()]
  def problems(ast, source, which) do
    # The module has always the same name, because each new name is an atom that stays
    {result, diagnostics} =
      :global.trans(
        {__MODULE__, self()},
        fn -> Code.with_diagnostics(fn -> compile(ast) end) end,
        [
          node()
        ]
      )

    found = for found <- diagnostics, problem?(found, which), do: text(found, source)

    case {result, Enum.uniq(found)} do
      {{:error, message}, []} -> [message]
      {_result, found} -> found
    end
  end

  defp compile(ast) do
    wrapped =
      quote do
        defmodule unquote(__MODULE__.Code) do
          @moduledoc false
          def run(var!(env)) do
            _ = var!(env)
            unquote(ast)
          end
        end
      end

    for {module, _binary} <- UserCode.compile(wrapped) do
      :code.purge(module)
      :code.delete(module)
    end

    :ok
  rescue
    error -> {:error, Exception.message(error)}
  end

  defp problem?(%{severity: :error}, _which), do: true
  defp problem?(%{message: message}, :all), do: message =~ ~r/is undefined/
  defp problem?(_warning, :errors), do: false

  defp text(%{message: message} = found, source) do
    [message | _details] = String.split(message, "\n\n", parts: 2)
    String.trim(message) <> at(found.position, String.split(source, "\n"))
  end

  defp at({line, _column}, lines), do: at(line, lines)

  defp at(line, lines) when is_integer(line) and line > 0,
    do: " (line #{line}: #{lines |> Enum.at(line - 1, "") |> String.trim()})"

  defp at(_nowhere, _lines), do: ""
end
