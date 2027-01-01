defmodule Blackboex.PlaygroundAgent.Prompts do
  @moduledoc """
  System and user prompts for the Playground AI agent. The prompts teach the
  model about the sandbox environment (`Blackboex.Playgrounds.Executor`):
  allowed modules, custom helpers, and the required response format.

  Prompts are intentionally specific to the Playground's single-file Elixir
  execution model — different from the multi-file API generation prompts.
  """

  alias Blackboex.Agents.TextAnswer
  alias Blackboex.Agents.UserPrompt
  alias Blackboex.LLM.PromptFragments
  alias Blackboex.Playgrounds.Executor

  @type run_type :: :generate | :edit
  @environment_rules """
  EXECUTION ENVIRONMENT (strict sandbox):
  - Elixir #{System.version()}. A run stops after 15s, and has little memory
  - Output captured through IO.puts / IO.inspect (max 64KB)
  - The final expression value is inspected at the end
  - FORBIDDEN: defmodule, Function.capture, File, System, :erlang, :os, :code, :port
  - The variable `env` has the env vars of the project, as text: env["API_TOKEN"]
  - Calls to the outside, flows and APIs: max 5 per run, and the run waits for them. No private addresses

  ALLOWED MODULES:
  #{Enum.join(Executor.allowed_modules(), ", ")}

  TABLES OF THE PROJECT:
  #{PromptFragments.table_functions()}
  They are the real data: change or delete rows only when the request asks for it.

  CUSTOM HELPERS (explicit alias):
  - Blackboex.Playgrounds.Http — get/2, post/3, put/3, patch/3, delete/2.
    Returns {:ok, %{status, headers, body}} | {:error, reason}.
  - Blackboex.Playgrounds.Api — only for the flows and the APIs of this project, named by the slug of the
    list in the request. Both return {:ok, answer} | {:error, text}, where answer is a map with text keys. Read only the
    fields that the list says, never a guess or a default in the place of one: a wrong value is worse than an error.
    call_flow(slug, input): needs no key.
    call_api(slug, params): for an API without a key.
    call_api(slug, params, env["SOME_KEY"]): for one that needs it. The person creates the key in the API and saves
    it in Settings > Env vars: say that in the summary, with the name. Never write a key in the code.

  #{PromptFragments.playground_reach()}
  REQUIRED STYLE:
  - As short as the request allows: a person reads this code to trust it. No checks for what cannot happen
  - Few comments, and only to explain a "why"
  - IO.puts for readable output (do not rely only on final result inspection)
  - Pattern matching in case/cond instead of nested if/else
  - Pipe operator |> for chaining transformations
  - Handle {:error, _} only from the functions that return it
  - Two decimals, for money: `Decimal.from_float(value / 1) |> Decimal.round(2)`, for any number

  #{TextAnswer.format("code", "```elixir")}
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
  - DO NOT rewrite parts unrelated to the request: change them with edits, and only where the request needs it
  - Preserve original comments and code style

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
  `:edit`, the current code is included above the request. `project` and `last_run` are the texts of
  `PlaygroundAgent.Project`.
  """
  @spec user_message(run_type(), String.t(), String.t() | nil,
          history: [%{role: String.t(), content: String.t()}],
          project: String.t(),
          last_run: String.t()
        ) ::
          String.t()
  def user_message(run_type, message, code_before, opts \\ []) do
    current =
      if run_type == :edit, do: UserPrompt.current("code", "`", "elixir", code_before)

    UserPrompt.build(message,
      history: opts[:history],
      current: "#{opts[:project]}#{current}#{opts[:last_run]}"
    )
  end
end
