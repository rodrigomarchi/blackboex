defmodule Blackboex.Agent.Session.SchemaRegistration do
  @moduledoc """
  Handles module compilation, registry registration, and OpenAPI schema extraction for Agent.Session.
  """

  require Logger

  alias Blackboex.Apis
  alias Blackboex.CodeGen
  alias Blackboex.CodeGen.Compiler

  @spec register_and_extract_schema(String.t(), String.t()) :: :ok
  def register_and_extract_schema(api_id, org_id) do
    api = Apis.get_api(org_id, api_id)
    do_register_module(api)
  rescue
    e ->
      Logger.error(
        "Failed to register module for API #{api_id}: #{Exception.message(e)}\n#{Exception.format_stacktrace(__STACKTRACE__)}"
      )

      :ok
  end

  @spec do_register_module(Blackboex.Apis.Api.t() | nil) :: :ok
  def do_register_module(nil), do: :ok

  def do_register_module(api) do
    source_files = Apis.get_source_for_compilation(api.id)

    if source_files == [] do
      :ok
    else
      compile_and_register(api, source_files)
    end
  end

  @spec compile_and_register(Blackboex.Apis.Api.t(), [map()]) :: :ok
  def compile_and_register(api, source_files) do
    case Compiler.compile_files(api, source_files) do
      {:ok, module} ->
        Apis.Registry.register(api.id, module)
        schema_attrs = extract_schema_attrs(module)
        Apis.update_api(api, Map.merge(%{status: "compiled"}, schema_attrs))
        :ok

      {:error, reason} ->
        Logger.warning("Failed to compile for registry: #{inspect(reason)}")
        :ok
    end
  end

  @spec extract_schema_attrs(module()) :: map()
  def extract_schema_attrs(module) do
    CodeGen.extract_schema_attrs(module)
  end
end
