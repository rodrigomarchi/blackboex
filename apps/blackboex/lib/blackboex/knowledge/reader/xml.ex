defmodule Blackboex.Knowledge.Reader.Xml do
  @moduledoc """
  The text of HTML and of the XML of other documents.

  It reads the marks one by one and builds no tree, so a wrong document is not an error, and nothing
  in it can load something else.
  """

  @entities %{
    "amp" => "&",
    "lt" => "<",
    "gt" => ">",
    "quot" => "\"",
    "apos" => "'",
    "nbsp" => " ",
    "ndash" => "–",
    "mdash" => "—",
    "hellip" => "…",
    "copy" => "©",
    "reg" => "®",
    "trade" => "™",
    "euro" => "€",
    "pound" => "£",
    "deg" => "°",
    "middot" => "·",
    "bull" => "•",
    "laquo" => "«",
    "raquo" => "»",
    "lsquo" => "‘",
    "rsquo" => "’",
    "ldquo" => "“",
    "rdquo" => "”"
  }

  @blocks ~w(address article aside blockquote body dd div dl dt fieldset figcaption figure footer form
    header hr li main nav ol p pre section table tbody tfoot thead title tr ul)
  @titles ~w(h1 h2 h3 h4 h5 h6)

  @type mark :: {:text, String.t()} | {:open, String.t(), String.t()} | {:close, String.t()}

  @doc "The marks and the texts, in their order. The name of a mark is in lowercase."
  @spec marks(String.t()) :: [mark()]
  def marks(document) do
    ~r/<!--.*?-->|<!\[CDATA\[.*?\]\]>|<[!?][^>]*>|<\/?[a-zA-Z](?:[^>"']|"[^"]*"|'[^']*')*>/s
    |> Regex.split(document, include_captures: true, trim: true)
    |> Enum.flat_map(&mark/1)
  end

  @doc "The page without its menus of code, with the titles as in Markdown."
  @spec html_text(String.t()) :: String.t()
  def html_text(html) do
    ~r/<(script|style|noscript|template|svg)\b.*?<\/\1\s*>/si
    |> Regex.replace(html, " ")
    |> marks()
    |> Enum.map_join(&html_mark/1)
    |> String.replace(~r/[ \t]*\n[ \t]*/, "\n")
    |> String.replace(~r/\n{3,}/, "\n\n")
  end

  @spec unescape(String.t()) :: String.t()
  def unescape(text) do
    Regex.replace(~r/&(#x[0-9a-f]{1,6}|#[0-9]{1,7}|[a-z]+);/i, text, fn whole, name ->
      entity(name) || whole
    end)
  end

  defp mark("<!--" <> _comment), do: []
  defp mark("<![CDATA[" <> data), do: [{:text, String.trim_trailing(data, "]]>")}]
  defp mark("<!" <> _declaration), do: []
  defp mark("<?" <> _instruction), do: []

  defp mark("</" <> rest),
    do: [{:close, rest |> String.trim_trailing(">") |> String.trim() |> String.downcase()}]

  defp mark(<<"<", first, _rest::binary>> = tag) when first in ?a..?z or first in ?A..?Z do
    [_all, name, attributes] = Regex.run(~r/\A<([^\s\/>]+)(.*)>\z/s, tag)
    name = String.downcase(name)
    open = {:open, name, attributes}
    if String.ends_with?(attributes, "/"), do: [open, {:close, name}], else: [open]
  end

  defp mark(text), do: [{:text, unescape(text)}]

  defp html_mark({:text, text}), do: String.replace(text, ~r/\s+/u, " ")

  defp html_mark({:open, "h" <> level = name, _attributes}) when name in @titles,
    do: "\n\n" <> String.duplicate("#", String.to_integer(level)) <> " "

  defp html_mark({:close, name}) when name in @titles, do: "\n\n"
  defp html_mark({:open, "br", _attributes}), do: "\n"
  defp html_mark({:open, "li", _attributes}), do: "\n- "
  defp html_mark({:close, name}) when name in ~w(td th), do: " | "
  defp html_mark({:close, name}) when name in ~w(li tr), do: "\n"
  defp html_mark({_mark, "tr", _attributes}), do: ""
  defp html_mark({:open, name, _attributes}) when name in @blocks, do: "\n\n"
  defp html_mark({:close, name}) when name in @blocks, do: "\n\n"
  defp html_mark(_inside_a_line), do: ""

  defp entity(<<"#", x, hex::binary>>) when x in ~c"xX", do: character(String.to_integer(hex, 16))
  defp entity("#" <> number), do: character(String.to_integer(number))
  defp entity(name), do: @entities[name]

  defp character(code) when code in 1..0xD7FF or code in 0xE000..0x10FFFF, do: <<code::utf8>>
  defp character(_code), do: nil
end
