defmodule Blackboex.Knowledge.Splitter do
  @moduledoc """
  Divides the text of a document into pieces for the search.

  A piece never mixes two sections. Inside a section, whole paragraphs stay together until the
  piece is full. Each piece knows the titles above it, because the text alone does not say what it
  is about.
  """

  # Enough for an idea, and small enough for several to fit in one question
  @size 1_200

  @type part :: {page :: pos_integer() | nil, text :: String.t()}
  @type piece :: %{heading: String.t() | nil, page: pos_integer() | nil, text: String.t()}

  @spec split([part()]) :: [piece()]
  def split(parts) do
    {pieces, state} =
      parts
      |> Enum.flat_map(&blocks/1)
      |> Enum.flat_map_reduce(%{titles: [], page: nil, texts: []}, &add/2)

    pieces ++ finish(state)
  end

  # ── Blocks ───────────────────────────────────────────────────

  defp blocks({page, text}) do
    ~r/^```.*?^```[^\n]*$/ms
    |> Regex.split(String.replace(text, ["\r\n", "\r"], "\n"), include_captures: true)
    |> Enum.flat_map(&sections/1)
    |> Enum.map(fn block -> {page, block} end)
  end

  # A line of code that starts with # is not a title
  defp sections("```" <> _rest = code), do: paragraphs(code)

  defp sections(text),
    do: text |> String.split(~r/\n\s*\n|\n(?=\#{1,6} )/) |> Enum.flat_map(&title_first/1)

  # A title can have its paragraph in the next line
  defp title_first(block) do
    case Regex.run(~r/\A\s*(\#{1,6}) +([^\n]+)(.*)\z/s, block) do
      [_all, marks, title, rest] ->
        [{:title, String.length(marks), clean_title(title)} | paragraphs(rest)]

      nil ->
        paragraphs(block)
    end
  end

  defp clean_title(title), do: title |> String.replace(~r/[*_`\#]+/, "") |> String.trim()

  defp paragraphs(text) do
    case String.trim(text) do
      "" -> []
      text -> text |> divide() |> Enum.map(&{:text, &1})
    end
  end

  # ── Pieces ───────────────────────────────────────────────────

  defp add({_page, {:title, level, title}}, state) do
    titles = Enum.filter(state.titles, fn {above, _title} -> above < level end)
    {finish(state), %{state | titles: titles ++ [{level, title}], texts: []}}
  end

  defp add({page, {:text, text}}, state) do
    if state.texts != [] and
         (page != state.page or size(state.texts) + String.length(text) > @size),
       do: {finish(state), %{state | texts: [text], page: page}},
       else: {[], %{state | texts: state.texts ++ [text], page: page}}
  end

  defp finish(%{texts: []}), do: []

  defp finish(state) do
    heading = Enum.map_join(state.titles, " › ", &elem(&1, 1))

    [
      %{
        heading: if(heading != "", do: String.slice(heading, 0, 300)),
        page: state.page,
        text: Enum.join(state.texts, "\n\n")
      }
    ]
  end

  defp size(texts), do: texts |> Enum.map(&String.length/1) |> Enum.sum()

  # ── Long paragraphs ──────────────────────────────────────────

  # By line, then by sentence, then by word, and only then anywhere
  defp divide(text), do: divide(text, [~r/(?<=\n)/, ~r/(?<=[.!?。！？])\s+/u, ~r/(?<=\s)/u])

  defp divide(text, separators) do
    cond do
      String.length(text) <= @size -> [text]
      separators == [] -> cut(text)
      true -> text |> String.split(hd(separators)) |> join_small(tl(separators))
    end
  end

  defp join_small(parts, separators) do
    parts
    |> Enum.flat_map(&divide(&1, separators))
    |> Enum.reject(&(String.trim(&1) == ""))
    |> Enum.chunk_while(
      "",
      fn part, piece ->
        joined = join(piece, part)

        if piece != "" and String.length(joined) > @size,
          do: {:cont, String.trim(piece), part},
          else: {:cont, joined}
      end,
      &{:cont, String.trim(&1), ""}
    )
  end

  defp join("", part), do: part

  defp join(piece, part),
    do: if(piece =~ ~r/\s\z/u, do: piece <> part, else: piece <> " " <> part)

  defp cut(text) do
    text |> String.graphemes() |> Enum.chunk_every(@size) |> Enum.map(&Enum.join/1)
  end
end
