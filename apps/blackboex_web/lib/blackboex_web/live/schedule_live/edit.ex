defmodule BlackboexWeb.ScheduleLive.Edit do
  @moduledoc "Creates or changes a schedule, with a preview of what it will do."
  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.Schedules.CadenceForm
  import BlackboexWeb.Components.Schedules.ScheduleFormat
  import BlackboexWeb.Components.TimeFormat
  import BlackboexWeb.Components.Shared.ClockDial
  import BlackboexWeb.Components.Shared.CodeEditorField
  import BlackboexWeb.Components.Shared.DayCalendar
  import BlackboexWeb.Components.Shared.FormSection
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.ItemPicker
  import BlackboexWeb.Components.Shared.Panel
  import BlackboexWeb.Components.Shared.UpcomingList
  import BlackboexWeb.Components.StatusHelpers, only: [field_type_classes: 1]
  import BlackboexWeb.Components.UI.InlineInput

  alias Blackboex.Flows
  alias Blackboex.Flows.SampleInput
  alias Blackboex.FlowSchedules
  alias Blackboex.FlowSchedules.Cadence
  alias Blackboex.FlowSchedules.FlowSchedule

  @default_cron "0 9 * * 1-5"

  @impl true
  def mount(params, _session, socket) do
    %{organization: org, project: project} = socket.assigns.current_scope
    socket = assign(socket, base: "/orgs/#{org.slug}/projects/#{project.slug}")

    case load_schedule(socket.assigns.live_action, params, project) do
      nil ->
        {:ok,
         socket
         |> put_flash(:error, "Schedule not found.")
         |> push_navigate(to: "#{socket.assigns.base}/schedules")}

      schedule ->
        {:ok, start(socket, schedule, project)}
    end
  end

  # ── Events ───────────────────────────────────────────────────

  @impl true
  def handle_event("cadence", %{"field" => field, "value" => value}, socket) do
    cadence = change_cadence(socket.assigns.cadence, field, value)
    {:noreply, socket |> assign(cadence: cadence) |> preview()}
  end

  def handle_event("cadence_cron", %{"cron" => cron}, socket) do
    cadence = %{socket.assigns.cadence | cron: String.trim(cron)}
    {:noreply, socket |> assign(cadence: cadence) |> preview()}
  end

  def handle_event("timezone", %{"timezone" => timezone}, socket),
    do: {:noreply, socket |> assign(timezone_input: timezone) |> put_timezone() |> preview()}

  def handle_event("search_flows", %{"search" => search}, socket),
    do: {:noreply, assign(socket, search: search)}

  def handle_event("change_flow", _params, socket),
    do: {:noreply, assign(socket, flow: nil, search: "")}

  def handle_event("pick_flow", %{"id" => id}, socket) do
    case Enum.find(socket.assigns.flows, &(&1.id == id)) do
      nil -> {:noreply, socket}
      flow -> {:noreply, put_flow(socket, flow, SampleInput.generate(flow))}
    end
  end

  def handle_event("input", %{"value" => value}, socket),
    do: {:noreply, assign(socket, input: value, input_error: nil)}

  def handle_event("save", _params, socket) do
    case Jason.decode(socket.assigns.input) do
      {:ok, %{} = input} -> save(socket, input)
      _not_an_object -> {:noreply, assign(socket, input_error: "Must be a JSON object")}
    end
  end

  # ── Render ───────────────────────────────────────────────────

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header
      title={if @schedule.id, do: "Edit schedule", else: "New schedule"}
      back_path={"#{@base}/schedules"}
      back_label="Back to schedules"
    />
    <.page>
      <div class="grid items-start gap-6 lg:grid-cols-[1fr_20rem]">
        <.panel variant="divided" padding="none">
          <.form_section title="Flow" icon="hero-arrow-path" icon_class="text-accent-violet">
            <.item_picker
              id="schedule-flow"
              items={@flows}
              selected={@flow}
              search={@search}
              placeholder="Search flows"
              icon="hero-arrow-path"
              color="accent-violet"
              locked={@schedule.id != nil}
              on_search="search_flows"
              on_pick="pick_flow"
              on_change="change_flow"
            />
          </.form_section>

          <.form_section title="Repeat" icon="hero-calendar-days" icon_class="text-accent-cyan">
            <.cadence_form cadence={@cadence} error={@cadence_error} />
          </.form_section>

          <.form_section title="Time zone" icon="hero-globe-alt" icon_class="text-accent-sky">
            <form id="schedule-timezone-form" phx-change="timezone" phx-submit="timezone">
              <.inline_input
                name="timezone"
                value={@timezone_input}
                list="timezones"
                autocomplete="off"
                phx-debounce="200"
                aria-label="Time zone"
              />
              <datalist id="timezones">
                <option :for={name <- @timezones} value={name} />
              </datalist>
            </form>
            <.hint :if={!@timezone_error} class="mt-2">
              It is
              <span class="font-semibold tabular-nums text-foreground">{clock(@local_now)}</span>
              there now. The time follows daylight saving.
            </.hint>
            <.hint :if={@timezone_error} tone="error" class="mt-2">
              Choose a time zone of the list.
            </.hint>
          </.form_section>

          <.form_section
            :if={@flow && @payload != []}
            title="Input"
            icon="hero-arrow-down-on-square"
            icon_class="text-accent-blue"
          >
            <.hint class="mb-3">
              Every run starts the flow with this. It also gets <code class="font-mono text-foreground">scheduled_at</code>.
            </.hint>
            <div class="mb-3 flex flex-wrap gap-1.5">
              <span
                :for={field <- @payload}
                class={"rounded px-1.5 py-0.5 font-mono text-2xs #{field_type_classes(field["type"])}"}
              >
                {field["name"]}{if field["required"], do: " *"}
              </span>
            </div>
            <.code_editor_field
              id={"schedule-input-#{@flow.id}"}
              value={@input}
              readonly={false}
              event="input"
              height="180px"
              max_height=""
              class="w-full rounded-lg"
            />
            <.hint :if={@input_error} tone="error" class="mt-2">{@input_error}</.hint>
          </.form_section>
        </.panel>

        <aside class="space-y-4 lg:sticky lg:top-6">
          <.panel class="space-y-5">
            <div class="flex items-center gap-3">
              <.clock_dial
                hours={cadence_hours(@cadence)}
                icon={cadence_icon(@cadence.kind)}
                class="text-accent-cyan"
              />
              <div class="min-w-0">
                <p class="text-sm font-semibold leading-snug" data-role="cadence-words">
                  {Cadence.describe(@cadence)}
                </p>
                <.hint icon="hero-globe-alt-mini" class="mt-0.5">{city(@timezone)}</.hint>
              </div>
            </div>
            <.day_calendar
              today={NaiveDateTime.to_date(@local_now)}
              lit={runs_on(@cadence)}
              class="text-accent-cyan"
            />
            <.form_choice label="Next runs">
              <.upcoming_list items={@runs} class="text-accent-cyan" />
              <.hint :if={@runs == []}>None</.hint>
            </.form_choice>
          </.panel>
          <div class="flex gap-2">
            <.button
              variant="primary"
              class="flex-1"
              phx-click="save"
              disabled={@flow == nil or @cadence_error != nil or @timezone_error}
              data-testid="schedule-save"
            >
              {if @schedule.id, do: "Save changes", else: "Create schedule"}
            </.button>
            <.button variant="outline" navigate={"#{@base}/schedules"}>Cancel</.button>
          </div>
          <.hint :if={@flow == nil}>Choose a flow to continue.</.hint>
          <.hint :if={@flow && @flow.status != "active"} tone="warning">
            This flow is a {@flow.status}. The schedule waits until you activate it.
          </.hint>
        </aside>
      </div>
    </.page>
    """
  end

  # ── Data ─────────────────────────────────────────────────────

  defp load_schedule(:edit, %{"id" => id}, project), do: FlowSchedules.get(project.id, id)

  defp load_schedule(:new, params, project) do
    flow = Enum.find(Flows.list_for_project(project.id, limit: 1000), &(&1.id == params["flow"]))
    %FlowSchedule{flow: flow, cron: params["cron"] || @default_cron, timezone: nil}
  end

  defp start(socket, schedule, project) do
    timezone = schedule.timezone || BlackboexWeb.ViewerTimezone.get(socket)
    flow = schedule.flow
    input = if schedule.id || !flow, do: schedule.input, else: SampleInput.generate(flow)

    socket
    |> assign(
      page_title: "Schedule",
      schedule: schedule,
      cadence: Cadence.from_cron(schedule.cron),
      timezone: timezone,
      timezone_input: timezone,
      timezone_error: false,
      timezones: FlowSchedules.timezones(),
      flows: Flows.list_for_project(project.id, limit: 1000),
      search: "",
      payload: []
    )
    |> put_flow(flow, input)
    |> preview()
  end

  defp put_flow(socket, nil, _input),
    do: assign(socket, flow: nil, input: "{}", input_error: nil)

  defp put_flow(socket, flow, input) do
    nodes = flow.definition["nodes"] || []
    start = Enum.find(nodes, %{}, &(&1["type"] == "start"))

    assign(socket,
      flow: flow,
      payload: start["data"]["payload_schema"] || [],
      input: Jason.encode!(input, pretty: true),
      input_error: nil
    )
  end

  defp put_timezone(%{assigns: %{timezone_input: name, timezones: timezones}} = socket) do
    if name in timezones,
      do: assign(socket, timezone: name, timezone_error: false),
      else: assign(socket, timezone_error: true)
  end

  defp preview(%{assigns: %{cadence: cadence, timezone: timezone}} = socket) do
    now = DateTime.utc_now()

    {runs, error} =
      case cadence |> Cadence.to_cron() |> FlowSchedules.parse_cron() do
        {:ok, expression} -> {FlowSchedules.runs(expression, timezone, now, limit: 5), nil}
        {:error, message} -> {[], "This #{message}."}
      end

    [local_now | locals] = FlowSchedules.to_local([now | runs], timezone)

    assign(socket,
      now: now,
      local_now: local_now,
      runs:
        for {run, local} <- Enum.zip(runs, locals) do
          {moment(local, NaiveDateTime.to_date(local_now)), until(run, now)}
        end,
      cadence_error: error
    )
  end

  defp change_cadence(cadence, "kind", kind) do
    kind = Enum.find([:minutes, :hourly, :daily, :weekly, :monthly, :custom], &("#{&1}" == kind))
    %{cadence | kind: kind || cadence.kind, cron: Cadence.to_cron(cadence)}
  end

  defp change_cadence(cadence, "all_weekdays", days),
    do: %{cadence | weekdays: days |> String.split(",") |> Enum.map(&String.to_integer/1)}

  defp change_cadence(cadence, field, value) do
    number = String.to_integer(value)

    case field do
      "interval" -> %{cadence | interval: number}
      "minute" -> %{cadence | minute: number}
      "hours" -> %{cadence | hours: toggle(cadence.hours, number)}
      "weekdays" -> %{cadence | weekdays: toggle(cadence.weekdays, number)}
      "days" -> %{cadence | days: toggle(cadence.days, number)}
    end
  end

  # The last one stays: a schedule without any time never runs
  defp toggle([number], number), do: [number]

  defp toggle(numbers, number),
    do: if(number in numbers, do: List.delete(numbers, number), else: [number | numbers])

  defp save(%{assigns: %{schedule: schedule, flow: flow}} = socket, input) do
    attrs = %{
      cron: Cadence.to_cron(socket.assigns.cadence),
      timezone: socket.assigns.timezone,
      input: input
    }

    result =
      if schedule.id,
        do: FlowSchedules.update(schedule, attrs),
        else: FlowSchedules.create(flow, attrs)

    case result do
      {:ok, _schedule} ->
        {:noreply,
         socket
         |> put_flash(:info, if(schedule.id, do: "Schedule saved.", else: "Schedule created."))
         |> push_navigate(to: "#{socket.assigns.base}/schedules")}

      {:error, changeset} ->
        {message, _options} = Keyword.get(changeset.errors, :input, {nil, []})
        {:noreply, assign(socket, input_error: message)}
    end
  end
end
