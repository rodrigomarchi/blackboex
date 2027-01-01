defmodule BlackboexWeb.Components.Shared.Markdown do
  @moduledoc """
  Markdown written by users or by AI, shown as HTML.

  This is the only place that marks converted Markdown as safe: MDEx escapes the HTML of the
  source and drops links that run code (`unsafe: false`).
  """

  use Phoenix.Component

  @options [
    extension: [table: true, strikethrough: true, autolink: true, tasklist: true, footnotes: true],
    render: [unsafe: false, escape: true],
    syntax_highlight: [engine: :lumis, opts: [formatter: {:html_inline, theme: "github_dark"}]]
  ]

  @doc "Renders Markdown. The styles come from `class`."
  attr :content, :string, default: nil
  attr :class, :string, default: "chat-markdown text-xs leading-relaxed"
  attr :breaks, :boolean, default: false, doc: "keeps each line, for a text that is not Markdown"

  @spec markdown(map()) :: Phoenix.LiveView.Rendered.t()
  def markdown(assigns) do
    ~H"""
    <div class={@class}>{to_safe_html(lines(@content, @breaks))}</div>
    """
  end

  defp lines(content, breaks),
    do: MDEx.new(markdown: content || "", render: [hardbreaks: breaks])

  @doc """
  A text to read as a page: titles that a link can point to, notes that stand out (`> [!TIP]`) and
  diagrams (a block of `mermaid`).
  """
  attr :id, :string, required: true
  attr :content, :string, default: nil

  @spec document(map()) :: Phoenix.LiveView.Rendered.t()
  def document(assigns) do
    ~H"""
    <div id={@id} class="document-markdown" phx-hook="MarkdownDiagrams" phx-update="ignore">
      {to_safe_html(parse(@content))}
    </div>
    """
  end

  @doc "The titles of a document, of the second level, with the address of each one in the page."
  @spec headings(String.t() | nil) :: [%{id: String.t(), text: String.t()}]
  def headings(content) do
    case MDEx.to_html(parse(content), @options) do
      {:ok, html} ->
        for [_all, id, title] <- Regex.scan(~r{<h2 id="([^"]+)">(.*?)<a href="#}s, html),
            do: %{id: id, text: title |> String.replace(~r/<[^>]+>/, "") |> unescape()}

      {:error, _reason} ->
        []
    end
  end

  defp unescape(text) do
    for {from, to} <- [
          {"&lt;", "<"},
          {"&gt;", ">"},
          {"&quot;", "\""},
          {"&#39;", "'"},
          {"&amp;", "&"}
        ],
        reduce: text,
        do: (text -> String.replace(text, from, to))
  end

  # Titles that a link can point to, and notes that stand out. The rest is in `@options`
  defp parse(content),
    do: MDEx.new(markdown: content || "", extension: [header_id_prefix: "", alerts: true])

  defp to_safe_html(content) do
    case MDEx.to_html(content, @options) do
      {:ok, html} -> Phoenix.HTML.raw(html)
      {:error, _reason} -> content
    end
  end
end
