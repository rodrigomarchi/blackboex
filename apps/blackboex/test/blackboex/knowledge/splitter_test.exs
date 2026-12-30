defmodule Blackboex.Knowledge.SplitterTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.Knowledge.Splitter

  test "never mixes two sections, and each piece knows the titles above it" do
    text = """
    Before any title.

    # Refunds
    You have 30 days.

    ## By card
    It goes back to the card.

    Two paragraphs stay together.
    # Shipping
    One day.
    """

    assert Splitter.split([{nil, text}]) == [
             %{heading: nil, page: nil, text: "Before any title."},
             %{heading: "Refunds", page: nil, text: "You have 30 days."},
             %{
               heading: "Refunds › By card",
               page: nil,
               text: "It goes back to the card.\n\nTwo paragraphs stay together."
             },
             %{heading: "Shipping", page: nil, text: "One day."}
           ]
  end

  test "a comment inside code is not a title" do
    code = "```bash\n# install it\n\nmake setup\n```"
    assert [%{heading: "Setup", text: ^code}] = Splitter.split([{nil, "# Setup\n\n" <> code}])
  end

  test "a long text is divided without losing a word" do
    words = for number <- 1..2_000, do: "word#{number}"
    sentences = words |> Enum.chunk_every(12) |> Enum.map_join(" ", &(Enum.join(&1, " ") <> "."))

    for text <- [sentences, Enum.join(words, " "), Enum.join(words, "\n")] do
      pieces = Splitter.split([{1, text}])
      assert length(pieces) > 5
      assert Enum.all?(pieces, &(String.length(&1.text) <= 1_200 and &1.page == 1))
      again = Enum.map_join(pieces, " ", & &1.text)
      assert String.split(again) == String.split(text)
    end

    assert [_, _, _] = Splitter.split([{nil, String.duplicate("a", 3_000)}])
  end

  test "a piece has one page, so the answer can say which" do
    pieces = Splitter.split([{1, "# Terms\n\nOne."}, {2, "Two."}])
    assert [%{page: 1, heading: "Terms"}, %{page: 2, heading: "Terms"}] = pieces
  end
end
