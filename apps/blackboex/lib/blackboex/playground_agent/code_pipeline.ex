defmodule Blackboex.PlaygroundAgent.CodePipeline do
  @moduledoc """
  Single-file Elixir code pipeline for the Playground AI agent.

  Streams tokens through the given callback and returns the whole new code and a summary, or only the
  answer to a question (`kind: :explain`).
  The code is checked as the Executor does before it runs, and nothing runs here: a script can
  call the outside.
  """

  alias Blackboex.Agents.SingleCall
  alias Blackboex.Agents.TextAnswer
  alias Blackboex.LLM.PromptSanitizer
  alias Blackboex.PlaygroundAgent.CodeParser
  alias Blackboex.PlaygroundAgent.Project
  alias Blackboex.PlaygroundAgent.Prompts
  alias Blackboex.Playgrounds.Executor

  @type run_type :: :generate | :edit

  @type result ::
          %{code: String.t(), summary: String.t()} | %{kind: :explain, summary: String.t()}

  @spec run(run_type(), String.t(), String.t() | nil, [
          {:playground_id, Ecto.UUID.t() | nil} | {atom(), term()}
        ]) ::
          {:ok, result()} | {:error, String.t()}
  def run(run_type, message, code_before, opts \\ []) when run_type in [:generate, :edit] do
    prompt =
      Prompts.user_message(run_type, message, code_before,
        history: opts[:history] || [],
        project: if(id = opts[:project_id], do: Project.describe(id)),
        last_run: if(id = opts[:playground_id], do: Project.last_run(id, code_before || ""))
      )

    with :ok <- PromptSanitizer.check_size(code_before || "") do
      check = &read(&1, code_before || "")
      SingleCall.run("playground_agent", Prompts.system_prompt(run_type), prompt, opts, check)
    end
  end

  defp read(answer, code_before) do
    answer
    |> TextAnswer.read(code_before, &CodeParser.extract_code/1)
    |> TextAnswer.check(&accept/2)
  end

  defp accept(code, summary) do
    case Executor.check(code) do
      :ok -> {:ok, %{code: code, summary: summary || "The code is ready."}}
      {:error, problem} -> {:error, "The playground does not accept this code: #{problem}"}
    end
  end
end
