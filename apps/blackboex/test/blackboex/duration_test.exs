defmodule Blackboex.DurationTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.Duration

  test "a time in its largest exact unit" do
    assert Duration.words(50) == "50ms"
    assert Duration.words(1_500) == "1500ms"
    assert Duration.words(1_000) == "1 second"
    assert Duration.words(5_000) == "5 seconds"
    assert Duration.words(60_000) == "1 minute"
    assert Duration.words(90_000) == "90 seconds"
    assert Duration.words(600_000) == "10 minutes"
    assert Duration.words(7_200_000) == "2 hours"
  end
end
