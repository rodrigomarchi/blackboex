defmodule Blackboex.Agents.TextAnswerTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.Agents.TextAnswer
  alias Blackboex.PageAgent.ContentParser

  @page "# Trip\n\n## Hotel\n\nNear the sea.\n\n## Food\n\nFish."

  defp read(answer, current \\ @page),
    do: TextAnswer.read(answer, current, &ContentParser.extract_content/1)

  defp edit(search, replace),
    do: "<<<<<<< SEARCH\n#{search}\n=======\n#{replace}\n>>>>>>> REPLACE\n"

  test "an answer to a question changes nothing, also when it shows a block" do
    assert {:answer, "It is near the sea:\n\n~~~\nsea\n~~~"} =
             read("Answer: It is near the sea:\n\n~~~\nsea\n~~~\n")
  end

  test "a whole text" do
    assert {:ok, "# New", "a new page."} =
             read("~~~markdown\n# New\n~~~\nSummary: a new page.", "")
  end

  test "edits change only their lines, one after the other" do
    answer =
      edit("Near the sea.", "In the centre.") <>
        "\n" <> edit("Fish.", "Fish.\n\n```elixir\n:ok\n```") <> "Summary: the hotel moved."

    assert {:ok, text, "the hotel moved."} = read(answer)

    assert text ==
             "# Trip\n\n## Hotel\n\nIn the centre.\n\n## Food\n\nFish.\n\n```elixir\n:ok\n```"
  end

  test "an empty REPLACE deletes" do
    answer = "<<<<<<< SEARCH\n\n## Food\n\nFish.\n=======\n>>>>>>> REPLACE"
    assert {:ok, "# Trip\n\n## Hotel\n\nNear the sea.\n", _summary} = read(answer)
  end

  test "a title that leaves does not leave its empty line" do
    answer = "<<<<<<< SEARCH\n# Trip\n=======\n>>>>>>> REPLACE"
    assert {:ok, "## Hotel" <> _rest, _summary} = read(answer)
  end

  test "an edit that is not in the text, or is in two places, changes nothing" do
    assert {:error, problem} = read(edit("Near the lake.", "x"))
    assert problem =~ "Near the lake."
    assert problem =~ "not in"

    assert {:error, problem} = read(edit("## ", "### "))
    assert problem =~ "more than one place"
  end

  test "an edit that does not end, or has no text to change" do
    assert {:error, problem} = read("<<<<<<< SEARCH\nFish.\n=======\nMeat.")
    assert problem =~ "does not end"
    assert {:error, _problem} = read(edit("a", "b"), "")
  end

  test "prose alone is refused: nobody knows if it is an answer or a change that was not made" do
    assert {:error, problem} = read("I changed the hotel.")
    assert problem =~ "Answer:"
  end

  test "a block that is empty or does not end" do
    assert {:error, _problem} = read("~~~markdown\n~~~")
    assert {:error, problem} = read("~~~markdown\n# Half")
    assert problem =~ "does not end"
  end

  test "a text that is the same is said, and is the result when the model insists" do
    assert {:unchanged, "all is well."} =
             read("~~~markdown\n#{@page}\n~~~\nSummary: all is well.")

    assert {:unchanged, nil} = read(edit("Fish.", "Fish."))
  end

  test "the summary is the one of the model, never a line of the text" do
    assert {:ok, _text, nil} = read("~~~markdown\n# A\nSummary: of the book\n~~~")

    assert {:ok, _text, "done."} =
             read("~~~markdown\nSummary: of the book\n~~~\nSummary: done.")
  end
end
