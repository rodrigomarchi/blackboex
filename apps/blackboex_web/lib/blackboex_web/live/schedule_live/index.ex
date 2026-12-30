defmodule BlackboexWeb.ScheduleLive.Index do
  @moduledoc """
  The flows of a project that run by themselves: what runs in the next 24 hours, and each
  schedule with its last runs and its next one. Refreshes by itself.
  """
  use BlackboexWeb, :live_view

  on_mount {BlackboexWeb.Hooks.ConfirmDialog, BlackboexWeb.ScheduleLive.IndexHelpers}

  import BlackboexWeb.Components.Schedules.ScheduleFormat
  import BlackboexWeb.Components.Shared.ClockDial
  import BlackboexWeb.Components.Shared.DayTimeline
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.LinkTile
  import BlackboexWeb.Components.Shared.Panel
  import BlackboexWeb.Components.Shared.StatusStrip
  import BlackboexWeb.Components.UI.Switch

  alias Blackboex.FlowSchedules
  alias Blackboex.FlowSchedules.Cadence

  @refresh_ms 15_000
  # One each minute
  @runs_a_day 24 * 60
  # More than this in a day is drawn as a band
  @max_marks 48

  @starters [
    {"0 9 * * *", "Every morning", "A report, a summary, a reminder at 09:00"},
    {"*/15 * * * *", "Every 15 minutes", "Check a service or sync some data"},
    {"0 9 * * 1", "Every Monday", "Start the week with the numbers of the last"},
    {"0 6 1 * *", "Every month", "Close the month on day 1, before work"}
  ]

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: :timer.send_interval(@refresh_ms, :refresh)

    {:ok,
     socket
     |> assign(
       page_title: "Schedules",
       timezone: BlackboexWeb.ViewerTimezone.get(socket),
       starters: @starters
     )
     |> load()}
  end

  @impl true
  def handle_info(:refresh, socket), do: {:noreply, load(socket)}

  @impl true
  def handle_event("toggle", %{"id" => id}, socket) do
    with_schedule(socket, id, fn schedule ->
      with {:ok, schedule} <- FlowSchedules.update(schedule, %{enabled: not schedule.enabled}),
           do: {:ok, if(schedule.enabled, do: "Schedule resumed.", else: "Schedule paused.")}
    end)
  end

  def handle_event("run_now", %{"id" => id}, socket) do
    with_schedule(socket, id, fn schedule ->
      with {:ok, _run} <- FlowSchedules.run_now(schedule),
           do: {:ok, "#{schedule.flow.name} started."}
    end)
  end

  def handle_event("delete", %{"id" => id}, socket) do
    with_schedule(socket, id, fn schedule ->
      with {:ok, _schedule} <- FlowSchedules.delete(schedule), do: {:ok, "Schedule deleted."}
    end)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header icon="hero-calendar-days" icon_class="text-accent-cyan" title="Schedules">
      <:actions>
        <span
          class="hidden items-center gap-1 text-xs text-muted-foreground sm:flex"
          title={"Times are in #{@timezone}"}
        >
          <.icon name="hero-globe-alt-mini" class="size-3.5" />
          {city(@timezone)} <span class="tabular-nums">{clock(@local_now)}</span>
        </span>
        <.button
          :if={@rows != []}
          variant="primary"
          size="sm"
          navigate={"#{@base}/schedules/new"}
          data-testid="schedule-new"
        >
          <.icon name="hero-plus" class="size-4" /> New schedule
        </.button>
      </:actions>
    </.page_header>

    <.page>
      <.nothing_scheduled :if={@rows == []} base={@base} starters={@starters} />

      <.panel :if={@next} padding="none" class="overflow-hidden">
        <div class="flex flex-wrap items-end justify-between gap-4 px-5 pb-3 pt-5">
          <div>
            <p class="text-xs text-muted-foreground">Next run</p>
            <p class="mt-1 text-2xl font-semibold tracking-tight" data-role="next-run">
              {@next.schedule.flow.name}
              <span class="text-accent-cyan">{until(@next.schedule.next_run_at, @now)}</span>
            </p>
          </div>
          <p class="text-sm text-muted-foreground">
            <span class="font-semibold tabular-nums text-foreground">{@today_count}</span>
            in the next 24 hours
          </p>
        </div>
        <div class="px-5 pb-4">
          <.day_timeline
            lanes={@lanes}
            now={@now}
            local_now={@local_now}
            icon="hero-arrow-path-micro"
            icon_class="text-accent-violet"
            class="text-accent-cyan"
          />
        </div>
      </.panel>

      <.panel :if={@rows != []} variant="divided" padding="none">
        <.schedule_row
          :for={row <- @rows}
          row={row}
          base={@base}
          now={@now}
          today={NaiveDateTime.to_date(@local_now)}
          timezone={@timezone}
        />
      </.panel>

      <.confirm_dialog
        :if={@confirm}
        title={@confirm.title}
        description={@confirm.description}
        variant={@confirm.variant}
        confirm_label={@confirm.confirm_label}
        on_confirm={JS.push(@confirm.event, value: @confirm.meta)}
      />
    </.page>
    """
  end

  attr :row, :map, required: true
  attr :base, :string, required: true
  attr :now, :any, required: true
  attr :today, :any, required: true
  attr :timezone, :string, required: true

  defp schedule_row(assigns) do
    assigns =
      assign(assigns,
        schedule: assigns.row.schedule,
        flow: assigns.row.schedule.flow,
        color: if(assigns.row.live, do: "text-accent-cyan", else: "text-muted-foreground"),
        flow_path: "#{assigns.base}/flows/#{assigns.row.schedule.flow_id}/edit",
        edit_path: "#{assigns.base}/schedules/#{assigns.row.schedule.id}/edit"
      )

    ~H"""
    <div
      class="grid grid-cols-[auto_1fr] items-center gap-x-4 gap-y-3 px-5 py-4 lg:grid-cols-[auto_1fr_8rem_9rem_auto]"
      data-role="schedule-row"
      data-id={@schedule.id}
    >
      <.clock_dial
        hours={cadence_hours(@row.cadence)}
        icon={cadence_icon(@row.cadence.kind)}
        class={@color}
      />

      <div class="min-w-0">
        <.link navigate={@edit_path} class="block truncate text-sm font-semibold hover:underline">
          {@flow.name}
        </.link>
        <p class={[
          "truncate text-sm",
          if(@row.live, do: "text-foreground/80", else: "text-muted-foreground")
        ]}>
          {Cadence.describe(@row.cadence)}
          <span :if={@schedule.timezone != @timezone} class="text-muted-foreground">
            · {city(@schedule.timezone)}
          </span>
        </p>
        <div class="mt-1.5 flex flex-wrap items-center gap-x-3 gap-y-1 text-2xs text-muted-foreground">
          <.week_strip
            :if={cadence_weekdays(@row.cadence) != []}
            days={cadence_weekdays(@row.cadence)}
            class={@color}
          />
          <.link :if={@flow.status != "active"} navigate={@flow_path} class="hover:underline">
            <.hint tone="warning">The flow is a {@flow.status}. Activate it to run</.hint>
          </.link>
          <.hint :if={@flow.error_flow} icon="hero-arrow-uturn-right-mini">
            If it fails, runs {@flow.error_flow.name}
          </.hint>
        </div>
      </div>

      <div class="col-start-2 lg:col-start-auto">
        <.status_strip items={@row.runs} />
      </div>

      <div class="col-start-2 lg:col-start-auto">
        <%= if @row.live do %>
          <p class="text-sm font-semibold tabular-nums">{until(@schedule.next_run_at, @now)}</p>
          <p class="text-xs text-muted-foreground">{moment(@row.next_local, @today)}</p>
        <% else %>
          <p class="text-sm text-muted-foreground">
            {if @schedule.enabled, do: "Waiting", else: "Paused"}
          </p>
        <% end %>
      </div>

      <div class="col-start-2 flex items-center gap-1 lg:col-start-auto">
        <.switch
          checked={@schedule.enabled}
          label={if @schedule.enabled, do: "Pause", else: "Resume"}
          phx-click="toggle"
          phx-value-id={@schedule.id}
          class="mr-2"
        />
        <.button
          variant="ghost-muted"
          size="icon-sm"
          phx-click="run_now"
          phx-value-id={@schedule.id}
          title="Run now"
          aria-label="Run now"
        >
          <.icon name="hero-play" class="size-4" />
        </.button>
        <.button
          variant="ghost-muted"
          size="icon-sm"
          navigate={@edit_path}
          title="Edit"
          aria-label="Edit"
        >
          <.icon name="hero-pencil-square" class="size-4" />
        </.button>
        <.button
          variant="ghost-muted"
          size="icon-sm"
          phx-click="request_confirm"
          phx-value-action="delete"
          phx-value-id={@schedule.id}
          title="Delete"
          aria-label="Delete"
          class="hover:text-destructive"
        >
          <.icon name="hero-trash" class="size-4" />
        </.button>
      </div>
    </div>
    """
  end

  attr :base, :string, required: true
  attr :starters, :list, required: true

  defp nothing_scheduled(assigns) do
    ~H"""
    <div class="mx-auto max-w-3xl py-10" data-role="schedules-empty">
      <h2 class="text-2xl font-semibold tracking-tight">Nothing runs by itself yet</h2>
      <p class="mt-2 max-w-xl text-sm text-muted-foreground">
        A schedule runs a flow at the times you choose. If the server is down at that time, the flow
        runs when it is back. Pick a starting point:
      </p>
      <div class="mt-8 grid gap-3 sm:grid-cols-2">
        <.link_tile
          :for={{cron, title, description} <- @starters}
          navigate={"#{@base}/schedules/new?#{URI.encode_query(cron: cron)}"}
          title={title}
          description={description}
        >
          <:media>
            <.clock_dial
              hours={cron |> Cadence.from_cron() |> cadence_hours()}
              icon={cadence_icon(Cadence.from_cron(cron).kind)}
              class="text-accent-cyan"
            />
          </:media>
        </.link_tile>
      </div>
      <.link navigate={"#{@base}/schedules/new"} class="link-primary mt-5 inline-block">
        Or choose your own times
      </.link>
    </div>
    """
  end

  # ── Data ─────────────────────────────────────────────────────

  defp load(socket) do
    %{current_scope: scope, timezone: timezone} = socket.assigns
    schedules = FlowSchedules.list_for_project(scope.project.id)
    now = DateTime.utc_now()
    [local_now | next_locals] = FlowSchedules.to_local([now | next_runs(schedules)], timezone)
    runs = FlowSchedules.recent_runs(schedules, 14)
    base = project_path(scope, "")

    rows =
      schedules
      |> Enum.zip(next_locals)
      |> Enum.map(fn {schedule, next_local} ->
        %{
          schedule: schedule,
          cadence: FlowSchedules.cadence(schedule),
          live: schedule.enabled and schedule.flow.status == "active",
          next_local: next_local,
          runs: runs |> Map.get(schedule.id, []) |> past_runs(base, timezone)
        }
      end)

    lanes = for %{live: true} = row <- rows, do: lane(row.schedule, now)

    assign(socket,
      base: base,
      rows: rows,
      next: Enum.find(rows, & &1.live),
      lanes: lanes,
      today_count: today_count(lanes),
      now: now,
      local_now: local_now
    )
  end

  # A paused schedule has no next run. Any time keeps the two lists together
  defp next_runs(schedules), do: Enum.map(schedules, &(&1.next_run_at || &1.inserted_at))

  defp lane(schedule, now) do
    {:ok, expression} = FlowSchedules.parse_cron(schedule.cron)
    until = DateTime.add(now, 24, :hour)
    opts = [limit: @runs_a_day, until: until]
    runs = FlowSchedules.runs(expression, schedule.timezone, now, opts)

    %{
      name: schedule.flow.name,
      full: length(runs) > @max_marks,
      marks: Enum.map(runs, &{&1, until(&1, now)})
    }
  end

  # Oldest first, with times for who looks at the page
  defp past_runs(runs, base, timezone) do
    times = Enum.map(runs, &DateTime.from_naive!(&1.inserted_at, "Etc/UTC"))
    locals = FlowSchedules.to_local(times, timezone)

    for {run, local} <- runs |> Enum.zip(locals) |> Enum.reverse() do
      %{
        status: run.status,
        title: "#{String.capitalize(run.status)} · #{Calendar.strftime(local, "%b %-d, %H:%M")}",
        path: "#{base}/flows/#{run.flow_id}/edit?execution=#{run.id}"
      }
    end
  end

  defp today_count(lanes) do
    count = lanes |> Enum.map(&length(&1.marks)) |> Enum.sum()
    "#{count} #{if count == 1, do: "run", else: "runs"}"
  end

  defp with_schedule(socket, id, fun) do
    with %{} = schedule <- FlowSchedules.get(socket.assigns.current_scope.project.id, id),
         {:ok, message} <- fun.(schedule) do
      {:noreply, socket |> put_flash(:info, message) |> load()}
    else
      _error ->
        {:noreply, socket |> put_flash(:error, "Could not change the schedule.") |> load()}
    end
  end
end
