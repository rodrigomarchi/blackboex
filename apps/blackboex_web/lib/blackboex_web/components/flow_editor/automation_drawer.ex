defmodule BlackboexWeb.Components.FlowEditor.AutomationDrawer do
  @moduledoc """
  How a flow starts without its editor: its form and its schedules, and the flow that runs when
  it fails.
  """
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Schedules.ScheduleFormat
  import BlackboexWeb.Components.TimeFormat
  import BlackboexWeb.Components.Shared.ClockDial
  import BlackboexWeb.Components.Shared.Drawer
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.Shared.LinkTile
  import BlackboexWeb.Components.Shared.Panel
  import BlackboexWeb.Components.UI.SectionHeading
  import BlackboexWeb.Components.UI.InlineSelect

  alias Blackboex.FlowSchedules
  alias Blackboex.FlowSchedules.Cadence
  alias Blackboex.Interfaces

  attr :show, :boolean, required: true
  attr :flow, :map, required: true
  attr :schedules, :list, required: true
  attr :form, :map, default: nil, doc: "the form that starts it"
  attr :flows, :list, required: true, doc: "the flows that can run when this one fails"
  attr :project_path, :string, required: true

  @spec automation_drawer(map()) :: Phoenix.LiveView.Rendered.t()
  def automation_drawer(assigns) do
    assigns = assign(assigns, now: DateTime.utc_now())

    ~H"""
    <.drawer
      :if={@show}
      title="Automation"
      icon="hero-calendar-days"
      icon_class="bg-accent-cyan/10 text-accent-cyan"
      on_close="close_automation_drawer"
      body_class="space-y-8 p-4"
      data-testid="flow-automation-drawer"
    >
      <section class="space-y-3">
        <.section_heading>People start it</.section_heading>
        <.link_tile
          :if={@form}
          navigate={"#{@project_path}/forms/#{@form.id}"}
          title={@form.title}
          description={if Interfaces.open?(@form), do: "Takes answers now", else: "Not published"}
          data-role="flow-form"
        >
          <:media><.icon_badge icon="hero-clipboard-document-list" color="accent-rose" /></:media>
        </.link_tile>
        <.button
          :if={!@form}
          variant="outline"
          class="h-auto w-full justify-start gap-4 whitespace-normal rounded-lg border-dashed bg-card p-4 text-left hover:border-primary hover:bg-card"
          phx-click="create_form"
          data-testid="flow-add-form"
        >
          <.icon name="hero-plus-circle" class="size-6 shrink-0 text-accent-rose" />
          <span>
            <span class="block text-sm font-semibold">Make a form</span>
            <span class="block text-xs font-normal text-muted-foreground">
              People fill in the fields of the Start step
            </span>
          </span>
        </.button>
      </section>

      <section class="space-y-3">
        <.section_heading>
          Runs by itself
          <:actions>
            <.button
              :if={@schedules != []}
              variant="outline"
              size="compact"
              navigate={"#{@project_path}/schedules/new?flow=#{@flow.id}"}
            >
              <.icon name="hero-plus-mini" class="size-3.5" /> Add
            </.button>
          </:actions>
        </.section_heading>

        <.link_tile
          :for={schedule <- @schedules}
          navigate={"#{@project_path}/schedules/#{schedule.id}/edit"}
          title={schedule |> FlowSchedules.cadence() |> Cadence.describe()}
          description={next_run(schedule, @flow, @now)}
          data-role="flow-schedule"
        >
          <:media>
            <.clock_dial
              hours={schedule |> FlowSchedules.cadence() |> cadence_hours()}
              icon={cadence_icon(FlowSchedules.cadence(schedule).kind)}
              class={if live?(schedule, @flow), do: "text-accent-cyan", else: "text-muted-foreground"}
            />
          </:media>
        </.link_tile>

        <.link_tile
          :if={@schedules == []}
          navigate={"#{@project_path}/schedules/new?flow=#{@flow.id}"}
          title="Add a schedule"
          description="It runs at the times that you choose"
          dashed
          data-testid="flow-add-schedule"
        >
          <:media><.icon name="hero-plus-circle" class="size-6 text-accent-cyan" /></:media>
        </.link_tile>
      </section>

      <section class="space-y-3">
        <.section_heading>When it fails</.section_heading>
        <div>
          <.panel padding="sm" class="flex items-center gap-3">
            <.icon name="hero-arrow-path" class="size-4 shrink-0 text-accent-violet" />
            <span class="truncate text-sm">{@flow.name}</span>
          </.panel>
          <div class="ml-5 flex h-9 items-center border-l-2 border-dashed border-accent-red/50 pl-3">
            <.hint tone="error" icon="hero-x-circle-mini">fails</.hint>
          </div>
          <form id="flow-error-flow-form" phx-change="set_error_flow">
            <.inline_select
              name="error_flow_id"
              value={@flow.error_flow_id || ""}
              options={[{"Nothing runs", ""} | Enum.map(@flows, &{&1.name, &1.id})]}
              aria-label="Flow that runs when this one fails"
              data-testid="flow-error-flow"
            />
          </form>
        </div>
        <.hint>
          That flow gets the error, the step that failed and the input of the run. Use it to warn
          your team, or to try something else.
        </.hint>
      </section>
    </.drawer>
    """
  end

  defp next_run(%{enabled: false}, _flow, _now), do: "Paused"

  defp next_run(schedule, flow, now) do
    if live?(schedule, flow),
      do: "#{until(schedule.next_run_at, now)} · #{city(schedule.timezone)}",
      else: "Waits until the flow is active"
  end

  defp live?(schedule, flow), do: schedule.enabled and flow.status == "active"
end
