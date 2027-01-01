defmodule Blackboex.PageAgent.Prompts do
  @moduledoc """
  System and user prompts for the Page editor AI agent. Tailored for prose
  edits (markdown documentation, notes, posts) — distinct from the Playground
  agent (Elixir code) and the API agent (multi-file handlers).
  """

  alias Blackboex.Agents.TextAnswer
  alias Blackboex.Agents.UserPrompt
  alias Blackboex.LLM.PromptFragments
  alias Blackboex.LLM.PromptSanitizer

  @type run_type :: :generate | :edit

  @editor_rules """
  CONTEXT:
  A page of a project in Blackboex: documentation, notes or any other text for people.
  It is plain MARKDOWN (CommonMark + GFM) in a visual editor. Headings, lists, task lists, quotes, code blocks,
  tables, links and images are all supported. A code block with the language `mermaid` is shown as a diagram.

  STYLE RULES:
  - Write in the language of the request, or in the one of the page when it has text
  - Prefer clear, direct sentences; avoid unnecessary jargon
  - The page already shows its title above the text: never write it again. The headings are ##, ### and ####, and lists when enumerating items
  - Every code block says its language, such as ```` ```bash ````
  - Do not include front matter, raw HTML, or metadata; only clean markdown

  TRUTH:
  - You see only this page, the request and the conversation. You do not open links, search the web, or read other
    pages, files, tables, flows or APIs
  - Never invent a fact that people will trust, such as a price, a date, a name, a link or a result. When the page
    needs one that nobody gave, write a placeholder that is easy to see, such as "[price]", and name it in the
    summary

  #{TextAnswer.format("page", "~~~markdown")}
  The fence of tildes lets the page have its own blocks with backticks.
  """

  @system_generate """
  You are an assistant that WRITES markdown pages for the
  Blackboex Pages editor. Given a user request, produce a complete,
  well-structured page.

  #{PromptFragments.instruction_hierarchy()}

  #{@editor_rules}
  """

  @system_edit """
  You are an assistant that EDITS markdown pages in the
  Blackboex Pages editor. Given the current content and a change request, apply
  ONLY the requested change while preserving the existing style, tone, and
  structure.

  #{PromptFragments.instruction_hierarchy()}

  IMPORTANT:
  - DO NOT rewrite parts unrelated to the request: change them with edits, and only where the request needs it
  - When a change makes another part of the page false, such as a total or a list of contents, change that part too

  #{@editor_rules}
  """

  @spec system_prompt(run_type()) :: String.t()
  def system_prompt(:generate), do: @system_generate
  def system_prompt(:edit), do: @system_edit

  @doc """
  Builds the user message. Optional `history` is a list of `%{role, content}`
  maps from previous turns, oldest-first; rendered as "Conversation history:".

  For `:generate`, only the request (plus optional history) is passed. For
  `:edit`, the whole current content is included above the request. `title` is the one of the page.
  """
  @spec user_message(run_type(), String.t(), String.t() | nil,
          history: [%{role: String.t(), content: String.t()}],
          title: String.t() | nil
        ) :: String.t()
  def user_message(run_type, message, content_before, opts \\ []) do
    current =
      if run_type == :edit, do: UserPrompt.current("content", "~", "markdown", content_before)

    UserPrompt.build(message,
      history: opts[:history],
      current: "#{title(opts[:title])}#{current}"
    )
  end

  defp title(nil), do: nil

  defp title(title) do
    title = title |> PromptSanitizer.sanitize() |> PromptFragments.untrusted_data_wrapper("title")
    "Title of the page:\n#{title}\n"
  end
end
