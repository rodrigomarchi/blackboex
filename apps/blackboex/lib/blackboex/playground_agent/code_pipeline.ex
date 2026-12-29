defmodule Blackboex.PlaygroundAgent.CodePipeline do
  @moduledoc """
  Single-file Elixir code pipeline for the Playground AI agent.

  Makes exactly ONE LLM call per run (no validation/fix loops like the API
  pipeline — the Executor sandbox catches runtime errors at execution time).
  Streams tokens through the given callback and returns the extracted code
  plus a short summary.
  """

  require Logger

  alias Blackboex.Agents.SingleCall
  alias Blackboex.LogSanitizer
  alias Blackboex.PlaygroundAgent.CodeParser
  alias Blackboex.PlaygroundAgent.Prompts

  @llm_user_error "LLM request failed. Please try again."

  @type run_type :: :generate | :edit

  @type result :: %{
          code: String.t(),
          summary: String.t(),
          input_tokens: non_neg_integer(),
          output_tokens: non_neg_integer(),
          cost_cents: non_neg_integer()
        }

  @spec run(run_type(), String.t(), String.t() | nil, SingleCall.opts()) ::
          {:ok, result()} | {:error, :not_configured | String.t()}
  def run(run_type, message, code_before, opts \\ []) when run_type in [:generate, :edit] do
    system = Prompts.system_prompt(run_type)
    prompt = Prompts.user_message(run_type, message, code_before, history: opts[:history] || [])

    with {:ok, content, usage} <- SingleCall.run("playground_agent", system, prompt, opts),
         {:ok, code} <- CodeParser.extract_code(content) do
      {:ok, Map.merge(usage, %{code: code, summary: CodeParser.extract_summary(content)})}
    else
      {:error, :not_configured} ->
        {:error, :not_configured}

      {:error, :no_code_block} ->
        {:error, "model response did not contain an Elixir code block"}

      {:error, reason} when is_binary(reason) ->
        {:error, reason}

      {:error, reason} ->
        Logger.warning("PlaygroundAgent LLM failure: #{LogSanitizer.sanitize(reason)}")
        {:error, @llm_user_error}
    end
  end
end
