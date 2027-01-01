defmodule Blackboex.CodeGen.Compiler do
  @moduledoc """
  Compiles validated code into live Elixir modules.

  Pipeline: validate AST -> build module -> compile -> return module atom.
  Uses Module.create/3 to ensure the compiled code matches the validated AST.
  """

  alias Blackboex.Apis.Api
  alias Blackboex.CodeGen.ASTHardener
  alias Blackboex.CodeGen.ASTValidator
  alias Blackboex.CodeGen.ModuleBuilder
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

  @spec compile(Api.t(), String.t()) ::
          {:ok, module()} | {:error, {:validation, [String.t()]} | {:compilation, term()}}
  def compile(%Api{} = api, source_code) do
    Tracer.with_span "blackboex.codegen.compile" do
      start_time = System.monotonic_time(:millisecond)
      module_name = module_name_for(api)
      template_type = Map.fetch!(@valid_template_types, api.template_type)

      result =
        with :ok <- check_handler_style(source_code),
             {:ok, _ast} <- validate(source_code, []),
             {:ok, full_code} <-
               ModuleBuilder.build_module(module_name, source_code, template_type),
             {:ok, full_ast} <- validate_full(full_code) do
          do_compile(module_name, full_ast, full_code, [%{path: @handler, content: source_code}])
        end

      duration_ms = System.monotonic_time(:millisecond) - start_time
      success = match?({:ok, _}, result)

      Tracer.set_attributes([
        {"blackboex.api_id", api.id},
        {"blackboex.success", success}
      ])

      Events.emit_compile(%{
        duration_ms: duration_ms,
        api_id: api.id,
        success: success
      })

      result
    end
  end

  @doc """
  Compiles multiple source files into independent modules with namespace injection.

  The handler file (`/src/handler.ex`) becomes the main Plug.Router module.
  Helper files (e.g. `/src/calculator.ex`) become namespaced modules under the API's
  namespace (e.g. `Blackboex.DynamicApi.Api_<id>.Calculator`), with aliases auto-injected
  into the handler module so user code can reference `Calculator` directly.

  ## Parameters

    * `api` - the Api struct (provides id and template_type)
    * `source_files` - list of `%{path: String.t(), content: String.t()}`

  Falls back to single-file `compile/2` when only one source file is present.
  """
  @spec compile_files(Api.t(), [%{path: String.t(), content: String.t()}]) ::
          {:ok, module()} | {:error, {:validation, [String.t()]} | {:compilation, term()}}
  def compile_files(%Api{} = api, source_files) when is_list(source_files) do
    case source_files do
      [] ->
        {:error, {:validation, ["No source files provided"]}}

      [single] ->
        compile(api, single.content || "")

      files ->
        compile_multi(api, files)
    end
  end

  defp compile_multi(api, source_files) do
    Tracer.with_span "blackboex.codegen.compile_files" do
      start_time = System.monotonic_time(:millisecond)
      module_name = module_name_for(api)
      template_type = Map.fetch!(@valid_template_types, api.template_type)

      {raw_handler, helper_files} = split_handler_and_helpers(source_files)
      handler_content = unwrap_handler_module(raw_handler)

      result =
        with :ok <- check_handler_style(handler_content),
             modules =
               Enum.flat_map(
                 [handler_content | contents(helper_files)],
                 &ASTValidator.defined_modules/1
               ),
             {:ok, _} <- validate(handler_content, modules),
             :ok <- validate_helpers(helper_files, modules),
             :ok <- validate_embedded_changesets(source_files),
             helper_modules = extract_helper_module_names(helper_files),
             namespaced_helpers = namespace_helpers(module_name, helper_files),
             :ok <- check_namespaces(module_name, helper_files, namespaced_helpers),
             {:ok, full_code} <-
               ModuleBuilder.build_module_with_helpers(
                 module_name,
                 handler_content,
                 template_type,
                 namespaced_helpers,
                 helper_modules
               ),
             {:ok, full_ast} <- validate_full(full_code) do
          do_compile(module_name, full_ast, full_code, source_files)
        end

      duration_ms = System.monotonic_time(:millisecond) - start_time
      success = match?({:ok, _}, result)

      Tracer.set_attributes([
        {"blackboex.api_id", api.id},
        {"blackboex.file_count", length(source_files)},
        {"blackboex.success", success}
      ])

      Events.emit_compile(%{
        duration_ms: duration_ms,
        api_id: api.id,
        success: success
      })

      result
    end
  end

  defp split_handler_and_helpers(source_files) do
    handler =
      Enum.find(source_files, List.first(source_files), fn f ->
        f.path == @handler
      end)

    helpers =
      Enum.reject(source_files, fn f ->
        (f.path || f[:path]) == (handler.path || handler[:path])
      end)

    {handler.content || handler[:content] || "", helpers}
  end

  defp validate_embedded_changesets(source_files) do
    all_content =
      Enum.map_join(source_files, "\n", fn file -> file.content || file[:content] || "" end)

    case embedded_changeset_issues(all_content) do
      [] -> :ok
      errors -> {:error, {:validation, errors}}
    end
  end

  defp contents(files), do: Enum.map(files, &(&1.content || ""))

  defp validate_helpers(helper_files, modules) do
    errors =
      Enum.flat_map(helper_files, fn file ->
        path = file.path || file[:path]
        content = file.content || file[:content] || ""

        case ASTValidator.validate(content, modules: modules) do
          {:ok, _} -> []
          {:error, reasons} -> Enum.map(reasons, &"#{path}: #{&1}")
        end
      end)

    case errors do
      [] -> :ok
      errs -> {:error, {:validation, errs}}
    end
  end

  defp extract_helper_module_names(helper_files) do
    Enum.flat_map(helper_files, fn file ->
      content = file.content || file[:content] || ""

      Regex.scan(~r/\bdefmodule\s+([A-Z]\w*(?:\.[A-Z]\w*)*)\b/, content)
      |> Enum.map(fn [_, name] -> name end)
    end)
  end

  defp namespace_helpers(base_module, helper_files) do
    Enum.map(helper_files, fn file ->
      content = file.content || file[:content] || ""

      namespaced =
        Regex.replace(~r/\bdefmodule\s+([A-Z]\w*(?:\.[A-Z]\w*)*)\b/, content, fn _, name ->
          "defmodule #{base_module}.#{name}"
        end)

      namespaced
    end)
  end

  # A helper file runs at the top level, so everything in it must be a module inside the
  # namespace of the API. Otherwise it could define a module for the whole system.
  defp check_namespaces(base_module, helper_files, namespaced_helpers) do
    base = String.split(base_module, ".")

    problems =
      for {file, code} <- Enum.zip(helper_files, namespaced_helpers),
          not only_modules_of?(code, base) do
        "#{file.path}: can only have modules inside: defmodule Name do ... end"
      end

    if problems == [], do: :ok, else: {:error, {:validation, problems}}
  end

  defp only_modules_of?(code, base) do
    case UserCode.parse(code) do
      {:ok, {:__block__, _, forms}} -> Enum.all?(forms, &module_of?(&1, base))
      {:ok, form} -> module_of?(form, base)
      {:error, _reason} -> false
    end
  end

  defp module_of?({:defmodule, _, [{:__aliases__, _, parts} | _]}, base) do
    names = Enum.map(parts, &(is_atom(&1) && Atom.to_string(&1)))
    List.starts_with?(names, base) and length(names) > length(base)
  end

  defp module_of?(_form, _base), do: false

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

  # These module names are always allowed; additional modules are allowed
  # if they use Blackboex.Schema (nested embedded schemas for embeds_one/embeds_many)
  # If the LLM wraps handler code in `defmodule Handler do ... end`,
  # strip the wrapper — the ModuleBuilder creates its own module.
  @spec unwrap_handler_module(String.t()) :: String.t()
  defp unwrap_handler_module(source_code) do
    # Match defmodule <Name> do ... end wrapping the entire file
    case Regex.run(
           ~r/\A\s*defmodule\s+\w+\s+do\n(.*)\nend\s*\z/s,
           String.trim(source_code)
         ) do
      [_, inner] -> String.trim(inner)
      nil -> source_code
    end
  end

  @allowed_dto_modules ~w(Request Response Params)

  defp check_handler_style(source_code) do
    issues =
      []
      |> check_pattern(
        source_code,
        ~r/\bjson\s*\(/,
        "uses json() — handler must return a plain map, not call json(conn, ...)"
      )
      |> check_pattern(
        source_code,
        ~r/\bput_status\s*\(/,
        "uses put_status() — handler must return a plain map, the framework handles HTTP status"
      )
      |> check_pattern(
        source_code,
        ~r/\bsend_resp\s*\(/,
        "uses send_resp() — handler must return a plain map, not send responses directly"
      )
      |> check_pattern(
        source_code,
        ~r/\bconn\b/,
        "references conn — handler must be a pure function receiving params and returning a map"
      )
      |> check_pattern(
        source_code,
        ~r/\belsif\b/,
        "uses elsif — Elixir has no elsif keyword; use `cond do`, `case`, or multi-clause functions"
      )
      |> check_defmodule(source_code)
      |> check_embedded_changesets(source_code)

    case issues do
      [] -> :ok
      errors -> {:error, {:validation, Enum.reverse(errors)}}
    end
  end

  # Flags nested schema modules that are used with embeds_one/embeds_many but
  # define changeset/1 — cast_embed calls changeset/2 and crashes at runtime
  # otherwise. Prevents a class of failures the prompt could only warn about.
  defp check_embedded_changesets(acc, source_code) do
    embedded_changeset_issues(source_code) ++ acc
  end

  @spec embedded_changeset_issues(String.t()) :: [String.t()]
  defp embedded_changeset_issues(source_code) do
    source_code
    |> embedded_schema_module_names()
    |> Enum.uniq()
    |> Enum.filter(&embedded_changeset_arity_one?(source_code, &1))
    |> Enum.map(fn mod ->
      "embedded schema #{mod} defines changeset/1 but is used with embeds_one/embeds_many — " <>
        "cast_embed calls changeset/2; define `def changeset(struct, params)` to avoid a runtime crash"
    end)
  end

  defp embedded_schema_module_names(source_code) do
    ~r/\bembeds_(?:one|many)\s+:\w+\s*,\s*([A-Z]\w*)/
    |> Regex.scan(source_code)
    |> Enum.map(fn [_, name] -> name end)
  end

  defp embedded_changeset_arity_one?(source_code, mod) do
    case embedded_module_body(source_code, mod) do
      nil ->
        false

      body ->
        case Regex.run(~r/\bdef\s+changeset\(([^)]*)\)/, body) do
          [_, params] -> not (String.contains?(params, ",") or String.contains?(params, "\\\\"))
          nil -> false
        end
    end
  end

  defp embedded_module_body(source_code, mod) do
    pattern = ~r/\bdefmodule\s+#{Regex.escape(mod)}\b([\s\S]*?)(?=\bdefmodule\s|\z)/

    case Regex.run(pattern, source_code) do
      [_, body] -> body
      nil -> nil
    end
  end

  defp check_defmodule(acc, source_code) do
    # Extract module names that use Blackboex.Schema (nested embedded schemas)
    schema_modules = extract_schema_modules(source_code)

    # Find all defmodule occurrences and check that they are allowed
    Regex.scan(~r/\bdefmodule\s+(\w+)\b/, source_code)
    |> Enum.reduce(acc, fn [_full, name], issues ->
      if name in @allowed_dto_modules or name in schema_modules do
        issues
      else
        [
          "defines disallowed module #{name} — only Request, Response, Params, and Blackboex.Schema modules are allowed"
          | issues
        ]
      end
    end)
  end

  defp extract_schema_modules(source_code) do
    # Match: defmodule Name do ... use Blackboex.Schema
    ~r/\bdefmodule\s+(\w+)\b[\s\S]*?use\s+Blackboex\.Schema/
    |> Regex.scan(source_code)
    |> Enum.map(fn [_full, name] -> name end)
  end

  defp check_pattern(acc, code, pattern, message) do
    if Regex.match?(pattern, code), do: [message | acc], else: acc
  end

  defp validate(source_code, modules) do
    case ASTValidator.validate(source_code, modules: modules, inside_module: true) do
      {:ok, ast} -> {:ok, ast}
      {:error, reasons} -> {:error, {:validation, reasons}}
    end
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
