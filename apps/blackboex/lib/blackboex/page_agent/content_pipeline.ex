defmodule Blackboex.PageAgent.ContentPipeline do
  @moduledoc """
  Markdown-content pipeline for the Page AI agent.

  Makes exactly ONE LLM call per run. Streams tokens through the given
  callback and returns the extracted markdown content plus a short summary.
  Unlike the playground pipeline, nothing is executed — the output is just
  prose that will be applied to the page's `content` field.
  """

  alias Blackboex.Agents.SingleCall
  alias Blackboex.PageAgent.ContentParser
  alias Blackboex.PageAgent.Prompts

  @type run_type :: :generate | :edit

  @type result :: %{
          content: String.t(),
          summary: String.t(),
          input_tokens: non_neg_integer(),
          output_tokens: non_neg_integer(),
          cost_micros: non_neg_integer()
        }

  @spec run(run_type(), String.t(), String.t() | nil, SingleCall.opts()) ::
          {:ok, result()} | {:error, :not_configured | String.t()}
  def run(run_type, message, content_before, opts \\ [])
      when run_type in [:generate, :edit] do
    system = Prompts.system_prompt(run_type)

    prompt =
      Prompts.user_message(run_type, message, content_before, history: opts[:history] || [])

    with {:ok, body, usage} <- SingleCall.run("page_agent", system, prompt, opts),
         {:ok, content} <- ContentParser.extract_content(body) do
      {:ok, Map.merge(usage, %{content: content, summary: ContentParser.extract_summary(body)})}
    else
      {:error, :no_content_block} ->
        {:error, "model response did not contain a markdown block"}

      {:error, reason} ->
        {:error, SingleCall.public_error("page_agent", reason)}
    end
  end
end
