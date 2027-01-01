defmodule Blackboex.PageAgent.ContentPipeline do
  @moduledoc """
  Markdown-content pipeline for the Page AI agent.

  Streams tokens through the given callback and returns the whole new content and a summary, or
  only the answer to a question (`kind: :explain`). Nothing is executed: the output is just prose
  for the `content` of the page.
  """

  alias Blackboex.Agents.SingleCall
  alias Blackboex.Agents.TextAnswer
  alias Blackboex.LLM.PromptSanitizer
  alias Blackboex.PageAgent.ContentParser
  alias Blackboex.PageAgent.Prompts

  @type run_type :: :generate | :edit

  @type result ::
          %{content: String.t(), summary: String.t()} | %{kind: :explain, summary: String.t()}

  @spec run(run_type(), String.t(), String.t() | nil, [
          {:title, String.t() | nil} | {atom(), term()}
        ]) ::
          {:ok, result()} | {:error, String.t()}
  def run(run_type, message, content_before, opts \\ [])
      when run_type in [:generate, :edit] do
    prompt =
      Prompts.user_message(run_type, message, content_before,
        history: opts[:history] || [],
        title: opts[:title]
      )

    with :ok <- PromptSanitizer.check_size(content_before || "") do
      SingleCall.run(
        "page_agent",
        Prompts.system_prompt(run_type),
        prompt,
        opts,
        &read(&1, content_before || "")
      )
    end
  end

  defp read(answer, content_before) do
    answer
    |> TextAnswer.read(content_before, &ContentParser.extract_content/1)
    |> TextAnswer.check(fn content, summary ->
      {:ok, %{content: content, summary: summary || "The page has a new text."}}
    end)
  end
end
