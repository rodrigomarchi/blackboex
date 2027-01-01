defmodule Blackboex.PlaygroundAgent.Prompts do
  @moduledoc """
  System and user prompts for the Playground AI agent. The prompts teach the
  model about the sandbox environment (`Blackboex.Playgrounds.Executor`):
  allowed modules, custom helpers, and the required response format.

  Prompts are intentionally specific to the Playground's single-file Elixir
  execution model — different from the multi-file API generation prompts.
  """

  alias Blackboex.Agents.UserPrompt
  alias Blackboex.LLM.PromptFragments
  alias Blackboex.Playgrounds.Executor

  @type run_type :: :generate | :edit
  @environment_rules """
  EXECUTION ENVIRONMENT (strict sandbox):
  - Elixir #{System.version()} running with a 15s timeout and max 10MB heap
  - Output captured through IO.puts / IO.inspect (max 64KB)
  - The final expression value is inspected at the end
  - FORBIDDEN: defmodule, Function.capture, File, System, :erlang, :os, :code, :port
  - The variable `env` has the env vars of the project, as text: env["API_TOKEN"]
  - HTTP: max 5 calls per execution, 3s timeout, SSRF blocked (no private IPs)

  ALLOWED MODULES:
  #{Enum.join(Executor.allowed_modules(), ", ")}

  CUSTOM HELPERS (explicit alias):
  - Blackboex.Playgrounds.Http — get/2, post/3, put/3, patch/3, delete/2.
    Returns {:ok, %{status, headers, body}} | {:error, reason}.
  - Blackboex.Playgrounds.Api — call_flow/4 (org_id, project_id, flow_slug, input; a flow of
    this project, no key needed), call_api/5 (with the key of the API).

  REQUIRED STYLE:
  - Comments in the language of the request, explaining the "why"
  - IO.puts for readable output (do not rely only on final result inspection)
  - Pattern matching in case/cond instead of nested if/else
  - Pipe operator |> for chaining transformations
  - Handle errors explicitly with {:ok, _} | {:error, _}

  RESPONSE FORMAT:
  Return EXACTLY one complete Elixir code block, with no prose before or after:

  ```elixir
  # full code here
  ```

  Optionally, add one line starting with "Summary:" AFTER the block, describing what the
  script does in one sentence, in the language of the request.
  """

  @system_generate """
  You are an assistant that writes single-file Elixir scripts to run in the
  Blackboex Playground. Given a user request, produce functional, readable,
  idiomatic code that runs in the sandbox described below.

  #{PromptFragments.instruction_hierarchy()}

  #{@environment_rules}
  """

  @system_edit """
  You are an assistant that EDITS single-file Elixir scripts for the Blackboex
  Playground. Given the current code and a change request, apply ONLY the
  requested change while preserving existing style, comments, and structure.

  #{PromptFragments.instruction_hierarchy()}

  IMPORTANT:
  - Preserve original comments and code style whenever possible
  - DO NOT rewrite parts unrelated to the request
  - Return the COMPLETE edited code (never diffs/patches)

  #{@environment_rules}
  """

  @spec system_prompt(run_type()) :: String.t()
  def system_prompt(:generate), do: @system_generate
  def system_prompt(:edit), do: @system_edit

  @doc """
  Builds the user message for a run. Optional `history` is a list of
  `%{role, content}` maps from previous turns of the current thread, oldest
  first; it gets rendered as a "Conversation history:" block so the LLM has
  context and behaves like a real thread.

  For `:generate`, only the request (plus optional history) is passed. For
  `:edit`, the current code is included above the request.
  """
  @spec user_message(run_type(), String.t(), String.t() | nil,
          history: [%{role: String.t(), content: String.t()}]
        ) ::
          String.t()
  def user_message(run_type, message, code_before, opts \\ []) do
    current =
      if run_type == :edit, do: UserPrompt.current("code", "`", "elixir", code_before)

    UserPrompt.build(message, history: opts[:history], current: current)
  end
end
