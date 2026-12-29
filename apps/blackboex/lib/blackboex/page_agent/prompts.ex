defmodule Blackboex.PageAgent.Prompts do
  @moduledoc """
  System and user prompts for the Page editor AI agent. Tailored for prose
  edits (markdown documentation, notes, posts) — distinct from the Playground
  agent (Elixir code) and the API agent (multi-file handlers).
  """

  alias Blackboex.Agents.UserPrompt
  alias Blackboex.LLM.PromptFragments

  @type run_type :: :generate | :edit

  @editor_rules """
  CONTEXT:
  You are editing a documentation/content page inside Blackboex.
  The content is written in plain MARKDOWN (CommonMark + GFM), rendered in a
  WYSIWYG editor (Tiptap). Headings, lists, quotes, code blocks, tables, links,
  and images are all supported.

  STYLE RULES:
  - Preserve the original content tone and voice whenever possible
  - Prefer clear, direct sentences; avoid unnecessary jargon
  - Use headings (#, ##, ###) to structure long sections
  - Use bullet lists when enumerating items
  - When including code, use ```` ```language ```` (for example ```` ```elixir ````)
  - Do not include front matter, raw HTML, or metadata; return clean markdown only

  REQUIRED RESPONSE FORMAT:
  Return EXACTLY one block delimited by double tildes (`~~~markdown` and `~~~`),
  containing the COMPLETE page content (not diffs/patches). This delimiter
  allows nested ```` ``` ```` code blocks without ambiguity.
  Do not write prose before the block.

  ~~~markdown
  full content here
  ~~~

  After the block, you may add one English line starting with "Summary:" that
  describes what you did in one sentence.
  """

  @system_generate """
  You are an assistant that WRITES markdown documentation pages for the
  Blackboex Pages editor. Given a user request, produce a complete,
  well-structured, idiomatic page.

  #{PromptFragments.instruction_hierarchy()}

  #{@editor_rules}
  """

  @system_edit """
  You are an assistant that EDITS markdown documentation pages in the
  Blackboex Pages editor. Given the current content and a change request, apply
  ONLY the requested change while preserving the existing style, tone, and
  structure.

  #{PromptFragments.instruction_hierarchy()}

  IMPORTANT:
  - Preserve original sections and style whenever possible
  - DO NOT rewrite parts unrelated to the request
  - Return the COMPLETE edited content (never diffs/patches)

  #{@editor_rules}
  """

  @spec system_prompt(run_type()) :: String.t()
  def system_prompt(:generate), do: @system_generate
  def system_prompt(:edit), do: @system_edit

  @doc """
  Builds the user message. Optional `history` is a list of `%{role, content}`
  maps from previous turns, oldest-first; rendered as "Conversation history:".

  For `:generate`, only the request (plus optional history) is passed. For
  `:edit`, the current content is included above the request, truncated to
  ~30k chars to avoid runaway prompts on huge pages.
  """
  @spec user_message(run_type(), String.t(), String.t() | nil,
          history: [%{role: String.t(), content: String.t()}]
        ) :: String.t()
  def user_message(run_type, message, content_before, opts \\ []) do
    current =
      if run_type == :edit, do: UserPrompt.current("content", "~~~", "markdown", content_before)

    UserPrompt.build(message, history: opts[:history], current: current)
  end
end
