defmodule Blackboex.Agent.FixPrompts do
  @moduledoc """
  Prompts that ask the LLM to fix what a check found (`Blackboex.Agent.Pipeline.Validation`).

  The LLM receives all the files with their paths, and answers with SEARCH/REPLACE edits that
  say which file they change. `Generation.apply_path_annotated_edits/2` applies them.
  """

  alias Blackboex.LLM.PromptFragments
  alias Blackboex.LLM.PromptSanitizer

  @max_code_chars 30_000
  @max_path_chars 200
  @max_context_chars 5_000
  @max_error_chars 10_000

  @type file_entry :: %{
          required(:path) => String.t(),
          required(:content) => String.t(),
          optional(:file_type) => String.t()
        }

  @doc "The `{system, prompt}` that fixes source files that do not compile."
  @spec fix_compilation([file_entry()], String.t(), String.t()) :: {String.t(), String.t()}
  def fix_compilation(files, errors, context_log \\ "") when is_list(files) do
    system = """
    You are an expert Elixir developer. Fix the compilation errors of these files using
    targeted edits.

    #{PromptFragments.instruction_hierarchy()}
    #{PromptFragments.handler_rules()}
    #{PromptFragments.allowed_and_prohibited_modules()}

    Common fixes:
    - "uses json()" → remove json(), return plain map instead: `%{result: value}`
    - "references conn" → remove conn parameter, receive params as plain map
    - "defines disallowed module" → only the modules of the files shown are allowed.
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
      WRONG: `String.to_existing_atom(key)`, `String.to_atom(key)`, `List.to_atom(chars)`
      RIGHT: `validation_errors(changeset)` (for the errors of a changeset)
      RIGHT: Use a map like `%{"key" => :key}` for known string-to-atom mappings

    #{PromptFragments.search_replace_format()}
    """

    {system, prompt(files, "Compilation Errors", "compiler error output", errors, context_log)}
  end

  @doc """
  The `{system, prompt}` that fixes tests that fail. `files` has the source files and the
  tests: the problem can be in any of them.
  """
  @spec fix_tests([file_entry()], String.t(), String.t()) :: {String.t(), String.t()}
  def fix_tests(files, failures, context_log \\ "") when is_list(files) do
    system = """
    You are an expert Elixir developer. Tests failed against the source files.
    Analyze whether the bug is in the source (/src) or in the test (/test).
    Fix the appropriate file using targeted edits.

    #{PromptFragments.instruction_hierarchy()}
    #{PromptFragments.handler_rules()}
    #{PromptFragments.allowed_and_prohibited_modules()}
    #{PromptFragments.test_rules()}

    - Prefer fixing the TESTS over the source. Only change the source if the logic is truly wrong.

    #{PromptFragments.search_replace_format()}
    """

    {system, prompt(files, "Test Failures", "test failure output", failures, context_log)}
  end

  defp prompt(files, title, label, problem, context_log) do
    problem = PromptSanitizer.sanitize(problem, max_chars: @max_error_chars)

    """
    #{context_section(context_log)}## #{title}
    #{PromptFragments.untrusted_data_wrapper(problem, label)}

    ## Files
    #{Enum.map_join(files, "\n", &file_section/1)}
    """
  end

  defp context_section(""), do: ""

  defp context_section(context_log) do
    context = PromptSanitizer.sanitize(context_log, max_chars: @max_context_chars)

    """
    ## Pipeline History (what happened before this fix — do NOT repeat previous mistakes)
    #{PromptFragments.untrusted_data_wrapper(context, "pipeline history")}

    """
  end

  defp file_section(file) do
    """
    ### #{PromptSanitizer.sanitize(file.path, max_chars: @max_path_chars)}
    ```elixir
    #{PromptSanitizer.sanitize(file.content, max_chars: @max_code_chars)}
    ```
    """
  end
end
