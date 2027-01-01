defmodule Blackboex.PageAgent.ContentPipeline do
  @moduledoc """
  Markdown-content pipeline for the Page AI agent.

  Streams tokens through the given callback and returns the extracted markdown content plus a
  short summary. Nothing is executed: the output is just prose for the `content` of the page.
  """

  alias Blackboex.Agents.SingleCall
  alias Blackboex.LLM.PromptSanitizer
  alias Blackboex.PageAgent.ContentParser
  alias Blackboex.PageAgent.Prompts

  @type run_type :: :generate | :edit

  @type result :: %{content: String.t(), summary: String.t()}

  @spec run(run_type(), String.t(), String.t() | nil, SingleCall.opts()) ::
          {:ok, result()} | {:error, String.t()}
  def run(run_type, message, content_before, opts \\ [])
      when run_type in [:generate, :edit] do
    prompt =
      Prompts.user_message(run_type, message, content_before, history: opts[:history] || [])

    with :ok <- PromptSanitizer.check_size(content_before || "") do
      SingleCall.run("page_agent", Prompts.system_prompt(run_type), prompt, opts, &read/1)
    end
  end

  defp read(answer) do
    case ContentParser.extract_content(answer) do
      {:ok, ""} ->
        {:error, "The markdown block is empty."}

      {:ok, content} ->
        {:ok, %{content: content, summary: ContentParser.extract_summary(answer)}}

      {:error, :no_block} ->
        {:error, "There is no markdown block. It starts with `~~~markdown` and ends with `~~~`."}

      {:error, :open_block} ->
        {:error, "The markdown block does not end. Its last line must be `~~~`."}
    end
  end
end
