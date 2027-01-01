defmodule Blackboex.Knowledge.SourcesTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.Knowledge.Sources

  defp hit(mark, document, fields \\ %{}),
    do: Map.merge(%{"source" => "[doc:#{mark}]", "document" => document, "text" => "x"}, fields)

  test "the marks of an answer become numbers, in the order of the answer" do
    hits = [
      hit("aaaaaaaa", "Refunds", %{"section" => "By card", "page" => 2}),
      hit("bbbbbbbb", "Shipping"),
      hit("cccccccc", "Shipping"),
      hit("dddddddd", "Not used")
    ]

    answer = "One day [doc:bbbbbbbb]. 30 days [doc:aaaaaaaa, doc:cccccccc]. Also [doc:cccccccc]."

    assert Sources.resolve(answer, hits) ==
             {"One day\u00B9. 30 days\u00B2 \u00B9. Also\u00B9.",
              [
                %{number: 1, document: "Shipping", place: nil},
                %{number: 2, document: "Refunds", place: "By card, page 2"}
              ]}
  end

  test "a mark that no search gave goes away" do
    assert Sources.resolve("It is so [doc:12345678].", []) == {"It is so.", []}
    assert Sources.clean("It is so [doc:12345678].") == "It is so."
  end

  test "a mark with another form goes away, and one with the whole id is still found" do
    id = "4835a59b-8300-4e9d-bd70-3465feb2f6a1"

    for mark <- ["[doc:#{id}]", "[doc: Refunds]", "[doc:12, doc:#{id}]"] do
      assert Sources.resolve("It is so #{mark}.", []) == {"It is so.", []}
    end

    assert {"It is so\u00B9.", [%{document: "Refunds"}]} =
             Sources.resolve("It is so [doc:#{id}].", [hit("4835a59b", "Refunds")])
  end

  test "results are found inside any data" do
    hit = hit("aaaaaaaa", "Refunds")
    assert Sources.hits(%{"a" => [%{"b" => [hit]}, 1], "c" => %{"source" => "web"}}) == [hit]
  end
end
