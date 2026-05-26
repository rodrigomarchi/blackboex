defmodule Blackboex.CodeGen do
  @moduledoc """
  The CodeGen context. Provides code generation infrastructure:
  compilation, linting, AST validation, sandboxed execution, and diff operations.
  """

  require Logger

  defdelegate compile(api, code), to: Blackboex.CodeGen.Compiler
  defdelegate compile_files(api, files), to: Blackboex.CodeGen.Compiler
  defdelegate validate_ast(code), to: Blackboex.CodeGen.ASTValidator, as: :validate
  defdelegate lint(code), to: Blackboex.CodeGen.Linter, as: :run_all
  defdelegate auto_format(code), to: Blackboex.CodeGen.Linter
  defdelegate execute_plug(module, conn, opts), to: Blackboex.CodeGen.Sandbox
  defdelegate compute_diff(old, new), to: Blackboex.CodeGen.DiffEngine
  defdelegate format_diff_summary(diff), to: Blackboex.CodeGen.DiffEngine
  defdelegate apply_search_replace(code, blocks), to: Blackboex.CodeGen.DiffEngine

  @spec extract_schema_attrs(module()) :: map()
  def extract_schema_attrs(module) do
    alias Blackboex.CodeGen.SchemaExtractor

    case SchemaExtractor.extract(module) do
      {:ok, %{request: req, response: resp} = schema} ->
        %{
          param_schema: SchemaExtractor.to_param_schema(schema),
          example_request: if(req, do: SchemaExtractor.generate_example(req), else: nil),
          example_response: if(resp, do: SchemaExtractor.generate_example(resp), else: nil)
        }

      {:error, _reason} ->
        %{}
    end
  rescue
    error ->
      Logger.warning("Schema extraction failed: #{Exception.message(error)}")
      %{}
  end
end
