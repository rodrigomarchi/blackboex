defmodule Blackboex.LLM.EditPrompts do
  @moduledoc """
  Prompt construction for conversational code editing.
  Uses SEARCH/REPLACE block format for efficient diff-based edits.
  """

  alias Blackboex.LLM.PromptFragments
  alias Blackboex.LLM.PromptSanitizer

  @max_history_messages 10
  @max_current_code_chars 30_000
  @max_history_chars 500
  @max_instruction_chars 10_000

  # ── System Prompts ──────────────────────────────────────────────────────

  @spec system_prompt() :: String.t()
  def system_prompt do
    """
    You are an expert Elixir developer helping a user refine their API handler code.

    ## Your Task
    The user will provide their current code and an instruction for how to modify it.
    Return ONLY the changes using SEARCH/REPLACE blocks. Do NOT return the full file.

    #{PromptFragments.search_replace_format()}

    Before the blocks, write a 1-3 sentence explanation of what you changed and why.

    #{PromptFragments.instruction_hierarchy()}
    #{PromptFragments.operating_contract()}
    #{PromptFragments.handler_rules()}
    #{PromptFragments.allowed_and_prohibited_modules()}

    ## Code Quality
    - Every `defmodule` MUST have `@moduledoc`
    - Every public `def` MUST have `@doc` and `@spec`
    - Pattern match in function heads, use guard clauses
    - Use the pipe operator `|>` for transformations
    - The code MUST have BOTH `defmodule Request` AND `defmodule Response`
    - Use `use Blackboex.Schema` for schemas
    """
  end

  # ── Prompt Builders ─────────────────────────────────────────────────────

  @spec build_edit_prompt(String.t(), String.t(), [map()]) :: String.t()
  def build_edit_prompt(current_code, instruction, history) do
    history_section = format_history(history)
    safe_current_code = PromptSanitizer.sanitize(current_code, max_chars: @max_current_code_chars)
    safe_instruction = PromptSanitizer.sanitize(instruction, max_chars: @max_instruction_chars)

    """
    #{history_section}## Current Code
    ```elixir
    #{safe_current_code}
    ```

    ## Instruction
    #{PromptFragments.untrusted_data_wrapper(safe_instruction, "user edit instruction")}

    Return ONLY SEARCH/REPLACE blocks for the changes needed.
    """
  end

  # ── Private ─────────────────────────────────────────────────────────────

  defp format_history([]), do: ""

  defp format_history(history) do
    recent = Enum.take(history, -@max_history_messages)

    formatted =
      recent
      |> Enum.map(fn msg ->
        role = msg |> Map.get("role", "") |> to_string() |> String.capitalize()

        content =
          PromptSanitizer.sanitize(msg["content"],
            max_chars: @max_history_chars,
            truncation: :ellipsis
          )

        "#{role}: #{content}"
      end)
      |> Enum.join("\n\n")

    """
    ## Conversation History
    #{formatted}

    """
  end
end
