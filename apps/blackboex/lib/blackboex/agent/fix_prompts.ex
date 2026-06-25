defmodule Blackboex.Agent.FixPrompts do
  @moduledoc """
  Focused prompts for code correction steps in the hybrid pipeline.
  Fix prompts use SEARCH/REPLACE edit format for efficiency — the LLM returns only
  the targeted changes instead of regenerating the entire code. Falls back to full
  code regeneration when edits can't be applied.
  """

  alias Blackboex.LLM.PromptFragments
  alias Blackboex.LLM.PromptParsers
  alias Blackboex.LLM.PromptSanitizer

  @max_code_chars 30_000
  @max_context_chars 5_000
  @max_error_chars 10_000

  @spec fix_compilation(String.t(), String.t(), String.t()) :: {String.t(), String.t()}
  def fix_compilation(code, errors, context_log \\ "") do
    system = """
    You are an expert Elixir developer. Fix compilation errors using targeted edits.

    #{PromptFragments.instruction_hierarchy()}
    #{PromptFragments.handler_rules()}
    #{PromptFragments.allowed_and_prohibited_modules()}

    Common fixes:
    - "uses json()" → remove json(), return plain map instead: `%{result: value}`
    - "references conn" → remove conn parameter, receive params as plain map
    - "defines disallowed module" → remove any `defmodule` except Request, Response, Params.
      Inline the logic or use `defp` helpers instead.
    - "elsif" or "missing terminator: end" near elsif → `elsif` DOES NOT EXIST in Elixir.
      Replace the entire if/elsif/else chain with `cond do`:
      WRONG: if x do ... elsif y do ... else ... end
      RIGHT: cond do
               x -> ...
               y -> ...
               true -> ...
             end
      Or even better, use pattern matching with multiple function clauses and guard clauses.
    - "changeset/2 is undefined" → Nested schemas used with embeds_one/embeds_many MUST
      define `changeset/2` (struct + params), NOT `changeset/1`. Fix:
      `def changeset(struct \\\\ %__MODULE__{}, params)` instead of `def changeset(params)`.
    - "too many unique atoms" → reduce code size: extract repeated map keys, merge
      similar functions, remove redundant default clauses. Keep total atoms well under 800.
    - "blocked function: String.to_existing_atom" or "String.to_atom" or "List.to_atom" →
      These functions are BLOCKED by the security validator. NEVER replace one with another.
      For `traverse_errors`, use the simple form: `fn {msg, _opts} -> msg end`.
      For any other atom conversion need, use a Map lookup or pattern matching instead.
      WRONG: `String.to_existing_atom(key)`, `String.to_atom(key)`, `List.to_atom(chars)`
      RIGHT: `fn {msg, _opts} -> msg end` (for traverse_errors)
      RIGHT: Use a map like `%{"key" => :key}` for known string-to-atom mappings

    #{PromptFragments.search_replace_format()}
    """

    context_section = build_context_section(context_log)
    safe_errors = sanitize_error_text(errors)
    safe_code = sanitize_code(code)

    prompt = """
    #{context_section}## Compilation Errors
    #{PromptFragments.untrusted_data_wrapper(safe_errors, "compiler error output")}

    ## Code to Fix
    #{safe_code}
    """

    {system, prompt}
  end

  @spec fix_lint(String.t(), String.t(), String.t()) :: {String.t(), String.t()}
  def fix_lint(code, issues, context_log \\ "") do
    system = """
    You are an expert Elixir developer. Fix linter issues using targeted edits.

    #{PromptFragments.instruction_hierarchy()}
    #{PromptFragments.handler_rules()}
    #{PromptFragments.allowed_and_prohibited_modules()}
    #{PromptFragments.code_quality_rules()}

    HOW TO FIX each issue type:

    "Missing @doc for function X" → Add @doc above @spec above def:
      @doc "Describes what X does."
      @spec x(map()) :: map()
      def x(params) do ...

    "Missing @spec for X/N" → Add @spec with correct arity:
      @spec x(map()) :: map()

    "Function X is too long (N lines, max 40)" → Extract logic into defp helpers:
      @spec validate(map()) :: {:ok, map()} | {:error, String.t()}
      defp validate(params) do ... end

    "Line N exceeds 120 characters" → Break into multiple lines or shorten

    "Deeply nested block at line N" → Refactor with `with` or pattern matching in function heads

    IMPORTANT: When splitting functions, keep total unique atoms under 800 to avoid compilation limits.

    #{PromptFragments.search_replace_format()}
    """

    context_section = build_context_section(context_log)
    safe_issues = sanitize_error_text(issues)
    safe_code = sanitize_code(code)

    prompt = """
    #{context_section}## Lint Issues
    #{PromptFragments.untrusted_data_wrapper(safe_issues, "linter output")}

    ## Code to Fix
    #{safe_code}
    """

    {system, prompt}
  end

  @spec fix_tests(String.t(), String.t(), String.t(), String.t()) :: {String.t(), String.t()}
  def fix_tests(code, test_code, failures, context_log \\ "") do
    system = """
    You are an expert Elixir developer. Tests failed against the handler code.
    Analyze whether the bug is in the handler or in the test.
    Fix the appropriate code using targeted edits.

    #{PromptFragments.instruction_hierarchy()}
    #{PromptFragments.handler_rules()}
    #{PromptFragments.allowed_and_prohibited_modules()}
    #{PromptFragments.test_rules()}

    - Prefer fixing the TESTS over the handler code. Only change the handler if the logic is truly wrong.

    ## Response Format

    Return edits in this format. Use ---CODE--- section ONLY if handler code needs changes,
    ---TESTS--- section ONLY if test code needs changes. Include both only if both need changes.

    If changing HANDLER code, use SEARCH/REPLACE blocks under ---CODE---:
    ---CODE---
    <<<<<<< SEARCH
    (exact lines to find in handler)
    =======
    (replacement)
    >>>>>>> REPLACE

    If changing TEST code, use SEARCH/REPLACE blocks under ---TESTS---:
    ---TESTS---
    <<<<<<< SEARCH
    (exact lines to find in tests)
    =======
    (replacement)
    >>>>>>> REPLACE
    """

    context_section = build_context_section(context_log)
    safe_failures = sanitize_error_text(failures)
    safe_code = sanitize_code(code)
    safe_test_code = sanitize_code(test_code)

    prompt = """
    #{context_section}## Test Failures
    #{PromptFragments.untrusted_data_wrapper(safe_failures, "test failure output")}

    ## Handler Code
    #{safe_code}

    ## Test Code
    #{safe_test_code}
    """

    {system, prompt}
  end

  @doc "Builds the prompt pair for fixing compilation errors in a multi-file API project."
  @spec fix_multi_file_compilation([map()], String.t()) :: {String.t(), String.t()}
  def fix_multi_file_compilation(files, error_text) when is_list(files) do
    all_code =
      files
      |> Enum.map(&format_file_for_prompt/1)
      |> Enum.join("\n\n")

    safe_error_text = sanitize_error_text(error_text)

    system = """
    You are fixing compilation errors in a multi-file Elixir project.
    The project has #{length(files)} source files.

    #{PromptFragments.instruction_hierarchy()}
    #{PromptFragments.handler_rules()}
    #{PromptFragments.allowed_and_prohibited_modules()}

    Common fixes (do NOT repeat past mistakes — read the errors carefully):
    - "blocked function: String.to_atom" / "String.to_existing_atom" / "List.to_atom" →
      These are PERMANENTLY blocked by the security validator. NEVER substitute one
      for another. Replace with a Map lookup or pattern matching.
      WRONG: `String.to_existing_atom(key)`, `String.to_atom(key)`, `List.to_atom(chars)`
      RIGHT: `case key do "foo" -> :foo; "bar" -> :bar; _ -> :unknown end`
      RIGHT: `Map.get(%{"foo" => :foo, "bar" => :bar}, key, :unknown)`
    - "defines disallowed module" → only Request, Response, Params allowed; inline the rest.
    - "uses json()" / "references conn" → handler returns plain maps; no Plug helpers.
    - "elsif" → does not exist in Elixir; use `cond do ... end` or pattern matching.

    Return fixes using path-annotated SEARCH/REPLACE blocks:

    <<<< /src/filename.ex
    <<<<<<< SEARCH
    (exact lines to find)
    =======
    (replacement lines)
    >>>>>>> REPLACE

    Only fix the files that have errors. Use the exact file paths shown.
    """

    prompt = """
    ## Source Files
    #{all_code}

    ## Compilation Errors
    #{PromptFragments.untrusted_data_wrapper(safe_error_text, "compiler error output")}

    Fix the errors using path-annotated SEARCH/REPLACE blocks.
    """

    {system, prompt}
  end

  # ── Parsers (delegated to PromptParsers) ──────────────────────

  @doc "Parse SEARCH/REPLACE blocks from LLM response into structured edits."
  @spec parse_search_replace_blocks(String.t()) :: [%{search: String.t(), replace: String.t()}]
  defdelegate parse_search_replace_blocks(response), to: PromptParsers

  @doc "Parse the ---CODE--- / ---TESTS--- format with SEARCH/REPLACE blocks."
  @spec parse_test_fix_edits(String.t()) ::
          {[%{search: String.t(), replace: String.t()}],
           [%{search: String.t(), replace: String.t()}]}
          | :error
  defdelegate parse_test_fix_edits(response), to: PromptParsers

  @doc "Parse the ---CODE--- / ---TESTS--- format from test fix responses (legacy full-code format)."
  @spec parse_code_and_tests(String.t()) :: {String.t(), String.t()} | :error
  defdelegate parse_code_and_tests(response), to: PromptParsers

  # ── Private Helpers ────────────────────────────────────────────

  @spec build_context_section(String.t()) :: String.t()
  defp build_context_section(""), do: ""

  defp build_context_section(context_log) do
    safe_context = PromptSanitizer.sanitize(context_log, max_chars: @max_context_chars)

    """
    ## Pipeline History (what happened before this fix — do NOT repeat previous mistakes)
    #{PromptFragments.untrusted_data_wrapper(safe_context, "pipeline history")}

    """
  end

  defp sanitize_code(code), do: PromptSanitizer.sanitize(code, max_chars: @max_code_chars)

  defp sanitize_error_text(text), do: PromptSanitizer.sanitize(text, max_chars: @max_error_chars)

  defp format_file_for_prompt(file) when is_map(file) do
    path = file_value(file, :path)
    content = file_value(file, :content)

    """
    ### #{PromptSanitizer.sanitize(path, max_chars: 200)}
    ```elixir
    #{sanitize_code(content)}
    ```
    """
  end

  defp file_value(file, key) do
    Map.get(file, key) || Map.get(file, Atom.to_string(key)) || ""
  end
end
