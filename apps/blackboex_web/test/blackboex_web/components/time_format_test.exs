defmodule BlackboexWeb.Components.TimeFormatTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias BlackboexWeb.Components.TimeFormat

  @now ~U[2026-03-10 12:00:00Z]

  test "says how long until a time, and how long ago" do
    for {seconds, until, since} <- [
          {0, "now", "just now"},
          {60, "in 1 min", "1 min ago"},
          {3 * 3600, "in 3 h", "3 h ago"},
          {24 * 3600, "in 1 day", "1 day ago"},
          {72 * 3600, "in 3 days", "3 days ago"}
        ] do
      assert TimeFormat.until(DateTime.add(@now, seconds), @now) == until
      assert TimeFormat.since(DateTime.add(@now, -seconds), @now) == since
    end
  end

  test "names the days close to today" do
    for {local, text} <- [
          {~N[2026-03-10 09:05:00], "Today, 09:05"},
          {~N[2026-03-11 09:05:00], "Tomorrow, 09:05"},
          {~N[2026-03-09 09:05:00], "Yesterday, 09:05"},
          {~N[2026-03-20 09:05:00], "Fri, Mar 20, 09:05"},
          {~N[2024-03-20 09:05:00], "Mar 20, 2024, 09:05"}
        ] do
      assert TimeFormat.moment(local, ~D[2026-03-10]) == text
    end
  end
end
