defmodule Blackboex.Knowledge.Sources do
  @moduledoc """
  Which documents an answer used.

  Each piece that a search gives has a mark, such as `[doc:1f3a9c04]`. The model writes the mark
  after what it takes from the piece, and a chat changes the marks into numbers, with the names of
  the documents below the answer.
  """

  # A model also writes marks of its own, and the person must see none of them
  @group ~r/\s*\[(doc:[^\]\n]*)\]/
  @mark ~r/doc:[0-9a-f]{8}/

  @type source :: %{number: pos_integer(), document: String.t(), place: String.t() | nil}

  @spec mark(Ecto.UUID.t()) :: String.t()
  def mark(<<start::binary-size(8), _rest::binary>>), do: "[doc:#{start}]"

  @doc """
  The answer with a number in the place of each mark, and what each number is. `hits` are the
  results of the searches, as `Blackboex.Knowledge.hit_map/1` gives them. A mark that no search gave
  goes away. Pieces of the same section of a document have the same number.
  """
  @spec resolve(String.t(), [map()]) :: {String.t(), [source()]}
  def resolve(answer, hits) do
    known = Map.new(hits, &{&1["source"], {&1["document"], place(&1)}})

    used =
      for [mark] <- Regex.scan(@mark, answer), found = known["[#{mark}]"], uniq: true, do: found

    numbers = used |> Enum.with_index(1) |> Map.new()

    text =
      Regex.replace(@group, answer, fn _all, marks ->
        for(
          [mark] <- Regex.scan(@mark, marks),
          number = numbers[known["[#{mark}]"]],
          uniq: true,
          do: number
        )
        |> Enum.map_join(" ", &superscript/1)
      end)

    {text,
     for(
       {{document, place}, number} <- Enum.sort_by(numbers, &elem(&1, 1)),
       do: %{number: number, document: document, place: place}
     )}
  end

  @spec any?(String.t()) :: boolean()
  def any?(answer), do: answer =~ @group

  @doc "The answer without any mark."
  @spec clean(String.t()) :: String.t()
  def clean(answer), do: Regex.replace(@group, answer, "")

  @doc "A text that a model still writes: without marks, and without one that is not complete yet."
  @spec clean_unfinished(String.t()) :: String.t()
  def clean_unfinished(text), do: Regex.replace(~r/\s*\[[^\]\n]{0,300}$/, clean(text), "")

  @doc "Every result of a search inside some data, such as the output of a step."
  @spec hits(term()) :: [map()]
  def hits(%{"source" => "[doc:" <> _rest, "document" => _name} = hit), do: [hit]
  def hits(%{} = map) when not is_struct(map), do: map |> Map.values() |> Enum.flat_map(&hits/1)
  def hits(list) when is_list(list), do: Enum.flat_map(list, &hits/1)
  def hits(_value), do: []

  defp place(%{"section" => section, "page" => page}), do: "#{section}, page #{page}"
  defp place(%{"section" => section}), do: section
  defp place(%{"page" => page}), do: "page #{page}"
  defp place(_hit), do: nil

  # The answer is Markdown, where these letters need nothing around them
  defp superscript(number) do
    digits = Enum.zip(~c"0123456789", ~w(⁰ ¹ ² ³ ⁴ ⁵ ⁶ ⁷ ⁸ ⁹)) |> Map.new()
    number |> Integer.to_charlist() |> Enum.map_join(&digits[&1])
  end
end
