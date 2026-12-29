defmodule BlackboexWeb.Components.Shared.Markdown do
  @moduledoc """
  Markdown written by users or by AI, shown as HTML.

  This is the only place that marks converted Markdown as safe: MDEx escapes the HTML of the
  source and drops links that run code (`unsafe: false`).
  """

  use Phoenix.Component

  @options [
    extension: [table: true, strikethrough: true, autolink: true, tasklist: true, footnotes: true],
    render: [unsafe: false],
    syntax_highlight: [engine: :lumis, opts: [formatter: {:html_inline, theme: "github_dark"}]]
  ]

  @doc "Renders Markdown. The styles come from `class`."
  attr :content, :string, default: nil
  attr :class, :string, default: "chat-markdown text-xs leading-relaxed"

  @spec markdown(map()) :: Phoenix.LiveView.Rendered.t()
  def markdown(assigns) do
    ~H"""
    <div class={@class}>{to_safe_html(@content || "")}</div>
    """
  end

  defp to_safe_html(content) do
    case MDEx.to_html(content, @options) do
      {:ok, html} -> Phoenix.HTML.raw(html)
      {:error, _reason} -> content
    end
  end
end
