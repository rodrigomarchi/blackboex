defmodule BlackboexWeb.Components.Schedules.CadenceForm do
  @moduledoc """
  Chooses how often a schedule runs, by clicking and not by writing cron. The LiveView gets the
  event `cadence`, with the `field` that changed and its `value`, and `cadence_cron`.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Button
  import BlackboexWeb.Components.Schedules.ScheduleFormat, only: [cadence_icon: 1]
  import BlackboexWeb.Components.Shared.ChoiceTiles
  import BlackboexWeb.Components.Shared.FormSection
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.ToggleGrid
  import BlackboexWeb.Components.UI.InlineInput

  alias Blackboex.FlowSchedules.Cadence

  @kinds [
    minutes: "Minutes",
    hourly: "Hourly",
    daily: "Daily",
    weekly: "Weekly",
    monthly: "Monthly",
    custom: "Cron"
  ]
  @weekdays [{1, "Mon"}, {2, "Tue"}, {3, "Wed"}, {4, "Thu"}, {5, "Fri"}, {6, "Sat"}, {0, "Sun"}]
  @weekday_groups [
    {"1,2,3,4,5", "Weekdays"},
    {"0,6", "Weekend"},
    {"0,1,2,3,4,5,6", "Every day"}
  ]
  @minutes Enum.to_list(0..55//5)

  attr :cadence, :map, required: true
  attr :error, :string, default: nil

  @spec cadence_form(map()) :: Phoenix.LiveView.Rendered.t()
  def cadence_form(assigns) do
    assigns =
      assign(assigns,
        kinds: for({kind, label} <- @kinds, do: {kind, label, cadence_icon(kind)}),
        weekdays: @weekdays,
        weekday_groups: @weekday_groups,
        intervals: for(interval <- Cadence.intervals(), do: {interval, "#{interval} min"}),
        minutes: for(m <- Enum.uniq(@minutes ++ [assigns.cadence.minute]), do: {m, ":#{pad(m)}"})
      )

    ~H"""
    <div class="space-y-6">
      <.choice_tiles
        options={@kinds}
        selected={@cadence.kind}
        event="cadence"
        field="kind"
        label="Repeat"
      />

      <.form_choice :if={@cadence.kind == :minutes} label="Every">
        <.toggle_grid
          options={@intervals}
          selected={[@cadence.interval]}
          event="cadence"
          field="interval"
        />
      </.form_choice>

      <.form_choice :if={@cadence.kind == :weekly} label="On">
        <:actions>
          <.button
            :for={{days, label} <- @weekday_groups}
            type="button"
            variant="link"
            size="compact"
            class="h-auto p-0"
            phx-click="cadence"
            phx-value-field="all_weekdays"
            value={days}
          >
            {label}
          </.button>
        </:actions>
        <.toggle_grid
          options={@weekdays}
          selected={@cadence.weekdays}
          event="cadence"
          field="weekdays"
          cols="7"
        />
      </.form_choice>

      <.form_choice :if={@cadence.kind == :monthly} label="On day">
        <.toggle_grid
          options={for day <- 1..31, do: {day, day}}
          selected={@cadence.days}
          event="cadence"
          field="days"
          cols="7"
        />
        <.hint :if={Enum.any?(@cadence.days, &(&1 > 28))} tone="warning" class="mt-2">
          Months without that day are skipped.
        </.hint>
      </.form_choice>

      <.form_choice :if={@cadence.kind in [:daily, :weekly, :monthly]} label="At">
        <div class="space-y-1.5">
          <.toggle_grid
            options={for hour <- 0..11, do: {hour, pad(hour)}}
            selected={@cadence.hours}
            event="cadence"
            field="hours"
            cols="12"
            icon="hero-moon-mini"
            icon_class="text-accent-purple"
          />
          <.toggle_grid
            options={for hour <- 12..23, do: {hour, pad(hour)}}
            selected={@cadence.hours}
            event="cadence"
            field="hours"
            cols="12"
            icon="hero-sun-mini"
            icon_class="text-accent-amber"
          />
        </div>
      </.form_choice>

      <.form_choice
        :if={@cadence.kind in [:hourly, :daily, :weekly, :monthly]}
        label="Minute"
      >
        <.toggle_grid
          options={@minutes}
          selected={[@cadence.minute]}
          event="cadence"
          field="minute"
          cols="12"
          icon="hero-clock-mini"
        />
      </.form_choice>

      <.form_choice :if={@cadence.kind == :custom} label="Cron expression">
        <form id="cadence-cron-form" phx-change="cadence_cron" phx-submit="cadence_cron">
          <.inline_input
            name="cron"
            value={@cadence.cron}
            placeholder="0 9 * * 1-5"
            autocomplete="off"
            spellcheck="false"
            phx-debounce="200"
            aria-label="Cron expression"
            class="h-12 text-center font-mono text-lg tracking-[0.3em]"
          />
        </form>
        <.hint class="mt-2">Minute, hour, day of the month, month and day of the week.</.hint>
      </.form_choice>

      <.hint :if={@error} tone="error">{@error}</.hint>
    </div>
    """
  end

  defp pad(number), do: String.pad_leading("#{number}", 2, "0")
end
