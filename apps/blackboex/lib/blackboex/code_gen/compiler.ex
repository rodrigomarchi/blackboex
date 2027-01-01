defmodule Blackboex.CodeGen.Compiler do
  @moduledoc """
  Compiles validated code into live Elixir modules.

  Pipeline: validate AST -> build module -> compile -> return module atom.
  Uses Module.create/3 to ensure the compiled code matches the validated AST.
  """

  alias Blackboex.Apis.Api
  alias Blackboex.CodeGen.ASTHardener
  alias Blackboex.CodeGen.ModuleBuilder
  alias Blackboex.CodeGen.SourceFiles
  alias Blackboex.CodeGen.UserCode
  alias Blackboex.Telemetry.Events

  require Logger
  require OpenTelemetry.Tracer, as: Tracer

  @handler "/src/handler.ex"

  @valid_template_types %{
    "computation" => :computation,
    "crud" => :crud,
    "webhook" => :webhook
  }

  @type problem :: {:validation, [String.t()]} | {:compilation, term()}

  @doc "Compiles an API that is only its handler."
  @spec compile(Api.t(), String.t()) :: {:ok, module()} | {:error, problem()}
  def compile(%Api{} = api, source_code),
    do: compile_files(api, [%{path: @handler, content: source_code}])

  @doc """
  Compiles the files of an API into its module, with the modules of the other files inside its
  namespace (`Blackboex.CodeGen.SourceFiles`).

  It replaces the module of this API that is loaded. To only check code, use `check_files/2`.
  """
  @spec compile_files(Api.t(), [SourceFiles.file()]) :: {:ok, module()} | {:error, problem()}
  def compile_files(%Api{} = api, source_files) when is_list(source_files) do
    Tracer.with_span "blackboex.codegen.compile_files" do
      start_time = System.monotonic_time(:millisecond)
      result = build_and_compile(api, source_files)
      duration_ms = System.monotonic_time(:millisecond) - start_time
      success = match?({:ok, _}, result)

      Tracer.set_attributes([
        {"blackboex.api_id", api.id},
        {"blackboex.file_count", length(source_files)},
        {"blackboex.success", success}
      ])

      Events.emit_compile(%{duration_ms: duration_ms, api_id: api.id, success: success})

      result
    end
  end

  @doc "Whether the files compile, without touching the code that answers the calls of the API."
  @spec check_files(Api.t(), [SourceFiles.file()]) :: :ok | {:error, problem()}
  def check_files(%Api{} = api, source_files) do
    with {:ok, module} <- compile_files(%Api{api | id: Ecto.UUID.generate()}, source_files),
         do: unload(module)
  end

  defp build_and_compile(api, source_files) do
    module_name = module_name_for(api)
    template_type = Map.fetch!(@valid_template_types, api.template_type)

    case SourceFiles.build(module_name, source_files) do
      {:ok, source} ->
        full_code = ModuleBuilder.build_module(module_name, source, template_type)

        with {:ok, full_ast} <- validate_full(full_code),
             do: do_compile(module_name, full_ast, full_code, source_files)

      {:error, problems} ->
        {:error, {:validation, problems}}
    end
  end

  @doc "Removes a compiled module, or the one of an API."
  @spec unload(Api.t() | module() | nil) :: :ok
  def unload(%Api{} = api), do: api |> module_name_for() |> existing_module() |> unload()
  def unload(nil), do: :ok

  def unload(module) when is_atom(module) do
    :code.purge(module)
    :code.delete(module)
    :ok
  end

  @doc "The compiled module of an API, or `nil` when it is not loaded."
  @spec loaded_module(Api.t()) :: module() | nil
  def loaded_module(%Api{} = api) do
    module = api |> module_name_for() |> existing_module()
    if module && Code.ensure_loaded?(module), do: module
  end

  @spec module_name_for(Api.t()) :: String.t()
  def module_name_for(%Api{id: id}),
    do: "Blackboex.DynamicApi.Api_#{String.replace(id, "-", "_")}"

  # Only the compiler creates the name
  defp existing_module(module_name) do
    Module.safe_concat([module_name])
  rescue
    ArgumentError -> nil
  end

  defp validate_full(full_code) do
    # The user code was already validated and the template is trusted, but the code that
    # runs is this one: harden it.
    case UserCode.parse(full_code) do
      {:ok, ast} -> {:ok, ASTHardener.harden(ast)}
      {:error, message} -> {:error, {:compilation, message}}
    end
  end

  defp do_compile(module_name, ast, full_code, files) do
    # Purge old version if it exists (hot reload)
    module_name |> existing_module() |> unload()

    # Capture compiler diagnostics for better error messages.
    {result, diagnostics} = capture_diagnostics(fn -> UserCode.compile(ast) end)

    case result do
      {:ok, compiled_modules} when is_list(compiled_modules) ->
        verify_module_compiled(compiled_modules, module_name)

      {:error, error} ->
        errors = format_compile_errors(diagnostics, error, full_code, files)
        Logger.debug("Compilation failed: #{errors}")
        {:error, {:compilation, errors}}
    end
  end

  defp verify_module_compiled(compiled_modules, module_name) do
    case Enum.find(compiled_modules, fn {module, _binary} -> inspect(module) == module_name end) do
      {module, _binary} -> {:ok, module}
      nil -> {:error, {:compilation, "Main module #{module_name} not found in compiled output"}}
    end
  end

  defp capture_diagnostics(fun) do
    Code.with_diagnostics(fn ->
      try do
        {:ok, fun.()}
      rescue
        error -> {:error, error}
      end
    end)
  end

  defp format_compile_errors(diagnostics, error, full_code, files) do
    lines = String.split(full_code, "\n")

    case Enum.filter(diagnostics, &(&1.severity == :error)) do
      [] -> Exception.message(error)
      errors -> Enum.map_join(errors, "\n", &"#{place(&1.position, lines, files)}#{&1.message}")
    end
  end

  # What is compiled has more lines than the files, so the text of the line finds the file
  defp place({line, _column}, lines, files), do: place(line, lines, files)

  defp place(line, lines, files) when is_integer(line) and line > 0 do
    text = lines |> Enum.at(line - 1, "") |> String.trim()

    places =
      for file <- files,
          {own, number} <- file.content |> to_string() |> String.split("\n") |> Enum.with_index(1),
          text != "" and String.trim(own) == text,
          do: "#{file.path}:#{number}: "

    case places do
      [place] -> place
      _none_or_many -> if(text == "", do: "", else: "in `#{text}`: ")
    end
  end

  defp place(_no_line, _lines, _files), do: ""
end
