defmodule Blackboex.CodeGen.SourceFiles do
  @moduledoc """
  Turns the files of an API into the text of its module. The compiler and the runner of the tests
  both start here, so code cannot work in one and fail in the other.

  `/src/handler.ex` is the body of the module. The other files have modules, which get the name of
  the API in front, come before it, and are known in it by their short names.
  """

  alias Blackboex.CodeGen.ASTValidator
  alias Blackboex.CodeGen.UserCode

  @handler "/src/handler.ex"

  @type file :: %{required(:path) => String.t(), required(:content) => String.t() | nil}

  @typedoc "`:before` goes before the module, and `:body` inside it."
  @type built :: %{before: String.t(), body: String.t()}

  @doc "Checks the files and puts them together for a module with the name `base`."
  @spec build(String.t(), [file()]) :: {:ok, built()} | {:error, [String.t()]}
  def build(_base, []), do: {:error, ["No source files provided"]}

  def build(base, files) do
    {raw_handler, helpers} = split_handler_and_helpers(files)
    handler = unwrap_handler_module(raw_handler)
    namespaced = namespace_helpers(base, helpers)

    with :ok <- check_handler_style(handler),
         modules = Enum.flat_map([handler | contents(helpers)], &ASTValidator.defined_modules/1),
         {:ok, _ast} <- ASTValidator.validate(handler, modules: modules, inside_module: true),
         :ok <- validate_helpers(helpers, modules),
         :ok <- validate_embedded_changesets(files),
         :ok <- check_namespaces(base, helpers, namespaced) do
      aliases = Enum.map(extract_helper_module_names(helpers), &"alias #{base}.#{&1}\n")
      before = short_names(base, helpers, modules) <> Enum.join(namespaced, "\n\n")
      {:ok, %{before: before, body: Enum.join(aliases) <> handler}}
    end
  end

  # The files also use each other. All in the first line, so the lines in the errors do not change
  defp short_names(_base, [], _modules), do: ""

  defp short_names(base, _helpers, modules) do
    modules
    |> Enum.map(&(&1 |> String.split(".") |> hd()))
    |> Enum.uniq()
    |> Enum.map_join(&"alias #{base}.#{&1}, warn: false; ")
  end

  defp split_handler_and_helpers(source_files) do
    handler =
      Enum.find(source_files, List.first(source_files), fn f ->
        f.path == @handler
      end)

    helpers =
      Enum.reject(source_files, fn f ->
        f.path == handler.path
      end)

    {handler.content || "", helpers}
  end

  defp validate_embedded_changesets(source_files) do
    all_content =
      Enum.map_join(source_files, "\n", fn file -> file.content || "" end)

    case embedded_changeset_issues(all_content) do
      [] -> :ok
      errors -> {:error, errors}
    end
  end

  defp contents(files), do: Enum.map(files, &(&1.content || ""))

  defp validate_helpers(helper_files, modules) do
    errors =
      Enum.flat_map(helper_files, fn file ->
        path = file.path
        content = file.content || ""

        case ASTValidator.validate(content, modules: modules) do
          {:ok, _} -> []
          {:error, reasons} -> Enum.map(reasons, &"#{path}: #{&1}")
        end
      end)

    case errors do
      [] -> :ok
      errs -> {:error, errs}
    end
  end

  defp extract_helper_module_names(helper_files) do
    Enum.flat_map(helper_files, fn file ->
      content = file.content || ""

      Regex.scan(~r/\bdefmodule\s+([A-Z]\w*(?:\.[A-Z]\w*)*)\b/, content)
      |> Enum.map(fn [_, name] -> name end)
    end)
  end

  defp namespace_helpers(base_module, helper_files) do
    Enum.map(helper_files, fn file ->
      content = file.content || ""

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

    if problems == [], do: :ok, else: {:error, problems}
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

  # If the LLM wraps handler code in `defmodule Handler do ... end`,
  # strip the wrapper — the ModuleBuilder creates its own module.
  @spec unwrap_handler_module(String.t()) :: String.t()
  defp unwrap_handler_module(source_code) do
    # A file that begins with `defmodule Request do` and ends with the `end` of a function looks the
    # same as text, so the parser says whether there is only one module
    with {:ok, {:defmodule, _, _}} <- UserCode.parse(source_code),
         [_, inner] <-
           Regex.run(~r/\A\s*defmodule\s+\w+\s+do\n(.*)\nend\s*\z/s, source_code) do
      String.trim(inner)
    else
      _other -> source_code
    end
  end

  # These module names are always allowed; additional modules are allowed
  # if they use Blackboex.Schema (nested embedded schemas for embeds_one/embeds_many)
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
      errors -> {:error, Enum.reverse(errors)}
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
end
