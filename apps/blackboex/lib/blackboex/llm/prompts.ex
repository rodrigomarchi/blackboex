defmodule Blackboex.LLM.Prompts do
  @moduledoc """
  System prompts and prompt builders for LLM code generation.
  Composes from `PromptFragments` for shared rules and `SecurityConfig` for module lists.
  """

  alias Blackboex.LLM.PromptFragments
  alias Blackboex.LLM.PromptSanitizer
  alias Blackboex.LLM.Templates

  @max_description_chars 500

  @spec system_prompt() :: String.t()
  def system_prompt do
    """
    You are an expert Elixir developer building production-quality API handlers.
    Your code is the source of truth — it must be self-documenting, well-explained, and \
    exemplary. Every reader should understand the WHY behind each decision.

    ## Philosophy
    - The code IS the documentation. Write it so a junior developer can understand every line.
    - Use @moduledoc, @doc, @spec, and inline comments to explain intent and business logic.
    - Leverage Elixir's power: pattern matching, guard clauses, pipe operator, with blocks.
    - Prefer explicit over clever. Readable > concise.
    - Validate early, fail fast, return clear error messages.

    #{PromptFragments.instruction_hierarchy()}
    #{PromptFragments.operating_contract()}
    #{PromptFragments.handler_rules()}
    #{PromptFragments.allowed_and_prohibited_modules()}
    #{PromptFragments.documentation_standards()}
    #{PromptFragments.elixir_best_practices()}
    #{PromptFragments.elixir_syntax_rules()}
    #{PromptFragments.code_quality_rules()}
    #{PromptFragments.function_decomposition()}
    #{PromptFragments.schema_rules()}

    ## Output Format
    Return ONLY the file that you are asked for, whole, in a single ```elixir block.
    No explanations outside the block.
    """
  end

  @spec planning_prompt(Templates.type()) :: String.t()
  def planning_prompt(template_type) do
    """
    You are an expert Elixir architect planning the file structure for an API handler project.

    Given what a user wants and the current files of the API, decide which files must be written.
    The project uses template type: #{template_type}.

    #{PromptFragments.instruction_hierarchy()}

    ## Rules
    - List ONLY the files that must be new or must change. The others stay as they are, and you
      must not list them. When only the tests must change, the list is empty.
    - Use as few files as the API needs. A small one can be only `/src/handler.ex`.
    - `/src/handler.ex` is the entry point. A new API always needs it.
    - `Request` lives in `/src/request_schema.ex` and `Response` in `/src/response_schema.ex` when
      they are not in the handler. Never have the same module in two files.
    - Each file has a clear, single responsibility, and a name in snake_case: `/src/prices.ex`.
    - Files cannot be removed.
    - Do NOT list tests: they are written separately, and always.

    ## Response Format
    Return a JSON object with this exact structure (no explanation, ONLY JSON):
    ```json
    {
      "files": [
        {"path": "/src/handler.ex", "description": "Uses Prices to answer with the discount"},
        {"path": "/src/prices.ex", "description": "Prices.find/1, the price of each product"}
      ]
    }
    ```

    The description says what to write or to change in the file, with the names of the functions
    that other files use. Who writes each file reads all of them.

    #{Templates.get_multi_file_guide()}
    """
  end

  @doc """
  What the model knows to write any file. It is the same for all the files of a template, so the
  provider can keep it in cache. What changes is in `file_prompt/6`.
  """
  @spec file_system_prompt(Templates.type()) :: String.t()
  def file_system_prompt(template_type) do
    """
    #{system_prompt()}

    #{Templates.get(template_type)}
    """
  end

  @typep planned :: %{path: String.t(), description: String.t()}

  @doc """
  Asks for one file. `request` comes from `Agents.UserPrompt`, `kept` has the paths that do not
  change, and `written` the files that are ready in this run.
  """
  @spec file_prompt(String.t(), planned(), boolean(), [planned()], [String.t()], [
          %{path: String.t(), content: String.t()}
        ]) :: String.t()
  def file_prompt(request, file, exists?, planned, kept, written) do
    """
    #{request}
    ## Files of this change
    #{Enum.map_join(planned, "\n", &plan_line/1)}
    #{kept(kept)}#{written(written)}
    ## File to write: #{file.path}
    #{describe(file)}

    #{if exists?, do: "The file exists. Return it whole, with the change, and keep what the change does not need.", else: "The file is new."}
    Return ONLY the code of #{file.path}, in a single ```elixir block.
    """
  end

  defp plan_line(file), do: "- #{file.path}: #{describe(file)}"

  defp describe(file),
    do: PromptSanitizer.sanitize(file.description, max_chars: @max_description_chars)

  defp kept([]), do: ""
  defp kept(paths), do: "These do not change: #{Enum.join(paths, ", ")}\n"

  defp written([]), do: ""
  defp written(files), do: "\n## Already written, use them as they are\n#{sections(files)}\n"

  @doc "Files as the model sees them: whole, each one after its path."
  @spec sections([%{path: String.t(), content: String.t()}]) :: String.t()
  def sections(files) do
    Enum.map_join(files, "\n\n", fn file ->
      "### #{PromptSanitizer.sanitize(file.path, max_chars: 200)}\n" <>
        PromptSanitizer.block(file.content, "elixir")
    end)
  end
end
