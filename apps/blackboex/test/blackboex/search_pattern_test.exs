defmodule Blackboex.SearchPatternTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.SearchPattern

  test "matches text that contains the term" do
    assert SearchPattern.contains("orders") == "%orders%"
  end

  test "the wildcards of SQL match only themselves" do
    assert SearchPattern.contains(~S(50%_a\b)) == ~S(%50\%\_a\\b%)
  end
end
