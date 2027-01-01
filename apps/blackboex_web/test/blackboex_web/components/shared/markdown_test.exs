defmodule BlackboexWeb.Components.Shared.MarkdownTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :unit

  import BlackboexWeb.Components.Shared.Markdown

  defp html(content), do: render_component(&markdown/1, content: content)

  test "renders nothing for missing content" do
    assert html(nil) =~ ~r|<div [^>]*></div>|
  end

  test "converts headings, bold text and tables" do
    assert html("# Hello") =~ ~r|<h1.*Hello|s
    assert html("**bold**") =~ "<strong>bold</strong>"
    assert html("| a | b |\n|---|---|\n| 1 | 2 |") =~ "<table"
  end

  test "keeps each line of a text only when it is asked" do
    refute html("one\ntwo") =~ "<br"
    assert render_component(&markdown/1, content: "one\ntwo", breaks: true) =~ "<br"
  end

  test "highlights code" do
    html = html("```elixir\nx = 1\n```")
    assert html =~ "language-elixir"
    assert html =~ ~r/<span style="color: #[0-9a-f]{6};">/
  end

  test "shows HTML as text" do
    assert html("wrap it in a <div>") =~ "wrap it in a &lt;div&gt;"
  end

  test "never lets the content run code" do
    refute html("```nosuchlang\n<script>\n```") =~ "<script>"
    refute html("<script>alert(1)</script>") =~ "<script>"
    refute html("<img src=x onerror=alert(1)>") =~ "<img"
    refute html("[link](javascript:alert(1))") =~ "javascript:"
  end
end
