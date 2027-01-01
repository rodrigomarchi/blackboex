defmodule Blackboex.Agent.Pipeline.EditsTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.Agent.Pipeline.Edits

  @files [
    %{path: "/src/handler.ex", content: "def a, do: 1\ndef b, do: 2\n"},
    %{path: "/src/prices.ex", content: "def a, do: 1\n"}
  ]

  defp block(search, replace),
    do: "<<<<<<< SEARCH\n#{search}\n=======\n#{replace}\n>>>>>>> REPLACE\n"

  defp edit(path, search, replace), do: "<<<< #{path}\n" <> block(search, replace)

  test "changes only the files that the answer names" do
    answer = "Here:\n" <> edit("/src/handler.ex", "def a, do: 1", "def a, do: 3")

    assert {[handler, prices], []} = Edits.apply(@files, answer)
    assert handler.content == "def a, do: 3\ndef b, do: 2\n"
    assert prices == Enum.at(@files, 1)
  end

  test "a file can have many edits, and a path can come back" do
    answer =
      edit("/src/handler.ex", "def a, do: 1", "def a, do: 3") <>
        block("def b, do: 2", "def b, do: 4") <>
        edit("/src/prices.ex", "def a, do: 1", "def a, do: 5") <>
        edit("/src/handler.ex", "def a, do: 3", "def a, do: 6")

    assert {[handler, prices], []} = Edits.apply(@files, answer)
    assert handler.content == "def a, do: 6\ndef b, do: 4\n"
    assert prices.content == "def a, do: 5\n"
  end

  test "an empty replacement removes the text" do
    answer = "<<<< /src/handler.ex\n<<<<<<< SEARCH\ndef b, do: 2\n=======\n>>>>>>> REPLACE"
    assert {[%{content: "def a, do: 1\n\n"}, _prices], []} = Edits.apply(@files, answer)
  end

  test "reads the lines of Windows" do
    answer = String.replace(edit("/src/prices.ex", "def a, do: 1", "def a, do: 2"), "\n", "\r\n")
    assert {[_handler, %{content: "def a, do: 2\n"}], []} = Edits.apply(@files, answer)
  end

  test "says what it could not apply, and applies the rest" do
    answer =
      edit("/src/handler.ex", "def c, do: 9", "def c, do: 1") <>
        edit("/src/other.ex", "a", "b") <> edit("/src/prices.ex", "def a, do: 1", "def a, do: 2")

    assert {[handler, prices], [not_found, no_file]} = Edits.apply(@files, answer)
    assert handler == hd(@files)
    assert prices.content == "def a, do: 2\n"
    assert not_found =~ "/src/handler.ex"
    assert not_found =~ "def c, do: 9"
    assert no_file == "There is no file /src/other.ex."
  end

  test "an answer without edits is a problem" do
    assert {@files, [_problem]} = Edits.apply(@files, "I do not know")
  end
end
