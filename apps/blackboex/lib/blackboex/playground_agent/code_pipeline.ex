defmodule Blackboex.PlaygroundAgent.CodePipeline do
  @moduledoc """
  Single-file Elixir code pipeline for the Playground AI agent.

  Streams tokens through the given callback and returns the extracted code plus a short summary.
  The code is checked as the Executor does before it runs, and nothing runs here: a script can
  call the outside.
  """

  alias Blackboex.Agents.SingleCall
  alias Blackboex.LLM.PromptSanitizer
  alias Blackboex.PlaygroundAgent.CodeParser
  alias Blackboex.PlaygroundAgent.Prompts
  alias Blackboex.Playgrounds.Executor

  @type run_type :: :generate | :edit

  @type result :: %{code: String.t(), summary: String.t()}

  @spec run(run_type(), String.t(), String.t() | nil, SingleCall.opts()) ::
          {:ok, result()} | {:error, String.t()}
  def run(run_type, message, code_before, opts \\ []) when run_type in [:generate, :edit] do
    prompt = Prompts.user_message(run_type, message, code_before, history: opts[:history] || [])

    with :ok <- PromptSanitizer.check_size(code_before || "") do
      SingleCall.run("playground_agent", Prompts.system_prompt(run_type), prompt, opts, &read/1)
    end
  end

  defp read(answer) do
    with {:ok, code} <- CodeParser.extract_code(answer),
         :ok <- Executor.check(code) do
      {:ok, %{code: code, summary: CodeParser.extract_summary(answer)}}
    else
      {:error, :no_block} ->
        {:error, "There is no Elixir code block. It starts with ```elixir and ends with ```."}

      {:error, :open_block} ->
        {:error, "The code block does not end, or its code is not complete."}

      {:error, problem} ->
        {:error, "The playground does not accept this code: #{problem}"}
    end
  end
end
