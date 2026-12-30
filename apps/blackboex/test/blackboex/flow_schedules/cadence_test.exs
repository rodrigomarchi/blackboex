defmodule Blackboex.FlowSchedules.CadenceTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.FlowSchedules.Cadence

  for {cron, kind, words} <- [
        {"* * * * *", :minutes, "Every minute"},
        {"*/15 * * * *", :minutes, "Every 15 minutes"},
        {"0 * * * *", :hourly, "Every hour, on the hour"},
        {"5 * * * *", :hourly, "Every hour at :05"},
        {"0 9 * * *", :daily, "Every day at 09:00"},
        {"30 9,13,17 * * *", :daily, "Every day at 09:30, 13:30 and 17:30"},
        {"0 9-17 * * *", :daily, "Every day every hour from 09:00 to 17:00"},
        {"0 9 * * 1-5", :weekly, "Weekdays at 09:00"},
        {"0 9 * * 0,6", :weekly, "Weekends at 09:00"},
        {"0 9 * * 1", :weekly, "Every Monday at 09:00"},
        {"0 9 * * 0,1,4", :weekly, "Monday, Thursday and Sunday at 09:00"},
        {"0 6 1 * *", :monthly, "Day 1 of every month at 06:00"},
        {"0 6 1,15 * *", :monthly, "Days 1 and 15 of every month at 06:00"},
        {"0 9 1 1 *", :custom, "Custom: 0 9 1 1 *"},
        {"0,30 9 * * *", :custom, "Custom: 0,30 9 * * *"},
        {"*/7 * * * *", :custom, "Custom: */7 * * * *"},
        {"0 9 1 * 1", :custom, "Custom: 0 9 1 * 1"},
        {"0 9 * * MON", :custom, "Custom: 0 9 * * MON"},
        {"@daily", :custom, "Custom: @daily"}
      ] do
    test "#{cron} is #{words}" do
      cadence = Cadence.from_cron(unquote(cron))
      assert cadence.kind == unquote(kind)
      assert Cadence.describe(cadence) == unquote(words)
      assert Cadence.to_cron(cadence) == unquote(cron)
    end
  end
end
