defmodule Blackboex.FlowExecutor.CodeEvaluator do
  @moduledoc """
  The only way flow nodes run code written by users: validate it, then evaluate the
  AST that `CodeGen.ASTValidator` returns.
  """

  alias Blackboex.CodeGen.ASTValidator

  @doc "Checks code without running it."
  @spec validate(String.t()) :: {:ok, Macro.t()} | {:error, [String.t()]}
  def validate(code), do: ASTValidator.validate(code, defmodule: false)

  @doc "Validates and evaluates code. Raises `ArgumentError` when the code is not allowed."
  @spec eval!(String.t(), keyword()) :: term()
  def eval!(code, bindings) do
    case validate(code) do
      {:ok, ast} -> eval_ast(ast, bindings)
      {:error, reasons} -> raise ArgumentError, Enum.join(reasons, "; ")
    end
  end

  @doc "Evaluates an AST returned by `validate/1`."
  @spec eval_ast(Macro.t(), keyword()) :: term()
  def eval_ast(ast, bindings) do
    {result, _bindings} = Code.eval_quoted(ast, bindings)
    result
  end
end
