defmodule BlackboexWeb.ProjectLive.Overview do
  @moduledoc """
  The first screen of a project: what needs a person now, what runs next, how much it worked, what
  AI cost and what is inside. An empty project shows what can be made in it.
  """
  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.Schedules.ScheduleFormat, only: [cadence_icon: 1]
  import BlackboexWeb.Components.Shared.DashboardHelpers, only: [format_cost: 1, format_number: 1]
  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.Shared.LimitBar
  import BlackboexWeb.Components.Shared.LinkTile
  import BlackboexWeb.Components.Shared.MiniBars
  import BlackboexWeb.Components.Shared.TitledPanel
  import BlackboexWeb.Components.TimeFormat
  import BlackboexWeb.Components.UI.SectionHeading

  alias Blackboex.Approvals
  alias Blackboex.FlowExecutions
  alias Blackboex.FlowSchedules
  alias Blackboex.FlowSchedules.Cadence
  alias Blackboex.LLM
  alias Blackboex.Projects
  alias Blackboex.Usage
  alias BlackboexWeb.Areas
  alias BlackboexWeb.Starters
  alias BlackboexWeb.Things

  @refresh_ms 30_000
  # Of each kind. The rest is one click away
  @few 5

  @makes [:flows, :chats, :forms, :apis, :tables, :knowledge, :pages, :playgrounds]

  @impl true
  def mount(_params, _session, %{assigns: %{current_scope: scope}} = socket) do
    if connected?(socket), do: :timer.send_interval(@refresh_ms, :refresh)

    {:ok,
     socket
     |> assign(
       page_title: scope.project.name,
       project: scope.project,
       base: project_path(scope, ""),
       makes: for(kind <- @makes, Things.allowed(kind, scope).create, do: Areas.get(kind))
     )
     |> load()}
  end

  # `Hooks.PendingApprovals` lets `:approvals_changed` arrive here
  @impl true
  def handle_info(message, socket) when message in [:refresh, :approvals_changed],
    do: {:noreply, load(socket)}

  defp load(%{assigns: %{project: project}} = socket) do
    now = DateTime.utc_now()
    inside = Projects.contents([project])[project.id] || %{}
    spending = LLM.spending_report([project.id], DateTime.to_date(now))

    assign(socket,
      now: now,
      inside: inside,
      approvals: project.id |> Approvals.list_pending() |> Enum.take(@few),
      failures: FlowExecutions.recent_failures(project.id, DateTime.add(now, -1, :day), @few),
      schedules: FlowSchedules.upcoming(project.id, @few),
      week: Usage.flows([project.id], :week),
      spending: spending,
      limit: LLM.spending_status(project)
    )
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header icon="hero-home" icon_class="text-accent-blue" title={@project.name} />
    <.page>
      <p :if={@project.description} class="max-w-2xl text-sm text-muted-foreground">
        {@project.description}
      </p>

      <.empty_project :if={@inside == %{}} makes={@makes} base={@base} />

      <div :if={@inside != %{}} class="grid items-start gap-4 lg:grid-cols-[3fr_2fr]">
        <div class="min-w-0 space-y-4">
          <.needs_you
            approvals={@approvals}
            failures={@failures}
            inside={@inside}
            base={@base}
            now={@now}
          />
          <.runs_next :if={@inside[:schedules]} schedules={@schedules} base={@base} now={@now} />
        </div>
        <div class="min-w-0 space-y-4">
          <.week week={@week} path={"#{@base}/usage"} />
          <.spending_of_month
            spending={@spending}
            limit={@limit}
            path={"#{@base}/usage/spending"}
          />
        </div>
      </div>

      <section :if={@inside != %{}} class="space-y-3">
        <.section_heading>In this project</.section_heading>
        <div class="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-5">
          <.link
            :for={area <- areas()}
            navigate={Areas.path(area, @current_scope)}
            class="group flex items-center gap-3 rounded-lg border bg-card p-3 transition-colors hover:border-primary"
            data-role="inside"
            data-area={area.key}
          >
            <.icon_badge icon={area.icon} color={area.color} />
            <span class="min-w-0">
              <span class={[
                "block text-lg font-semibold leading-tight tabular-nums",
                !@inside[area.key] && "text-muted-foreground/50"
              ]}>
                {@inside[area.key] || 0}
              </span>
              <span class="block truncate text-xs text-muted-foreground">{area.title}</span>
            </span>
          </.link>
        </div>
      </section>
    </.page>
    """
  end

  attr :makes, :list, required: true
  attr :base, :string, required: true

  defp empty_project(assigns) do
    ~H"""
    <div class="mx-auto max-w-4xl py-6" data-role="empty-project">
      <h2 class="text-2xl font-semibold tracking-tight">What will this project do?</h2>
      <p class="mt-2 max-w-xl text-sm text-muted-foreground">
        {if @makes == [],
          do: "There is nothing here yet. Who edits this project can make the first thing.",
          else:
            "Start with any of these. They work together: a chat can search your documents, and a flow can keep the answers of a form in a table."}
      </p>
      <div class="mt-6 grid gap-3 sm:grid-cols-2">
        <.link_tile
          :for={area <- @makes}
          navigate={"#{@base}#{area.path}/new"}
          title={area.title}
          description={Starters.about(area.key).lead}
          data-area={area.key}
        >
          <:media><.icon_badge icon={area.icon} color={area.color} size="md" /></:media>
        </.link_tile>
      </div>
    </div>
    """
  end

  attr :approvals, :list, required: true
  attr :failures, :list, required: true
  attr :inside, :map, required: true
  attr :base, :string, required: true
  attr :now, :any, required: true

  defp needs_you(assigns) do
    ~H"""
    <.titled_panel
      title="Needs you"
      icon="hero-hand-raised"
      icon_class="text-accent-amber"
      data-role="needs-you"
    >
      <div
        :if={@approvals == [] and @failures == []}
        class="flex items-center gap-3 px-4 py-6 text-sm text-muted-foreground"
      >
        <.icon name="hero-check-circle" class="size-5 shrink-0 text-accent-emerald" />
        Nobody waits for a decision, and nothing failed in the last day.
      </div>
      <ul :if={@approvals != [] or @failures != []} class="divide-y">
        <.item
          :for={approval <- @approvals}
          path={"#{@base}/approvals"}
          icon="hero-hand-raised"
          color="accent-amber"
          name={approval.title}
          detail="Waiting for a decision"
          time={since(approval.inserted_at, @now)}
          role="waiting"
        />
        <.more count={(@inside[:approvals] || 0) - length(@approvals)} path={"#{@base}/approvals"}>
          waiting for a decision
        </.more>
        <.item
          :for={run <- @failures}
          path={"#{@base}/flows/#{run.flow_id}/edit?execution=#{run.id}"}
          icon="hero-exclamation-triangle"
          color="accent-red"
          name={run.flow.name}
          detail={run.error || "Failed"}
          time={since(run.inserted_at, @now)}
          role="failed"
        />
        <.more count={(@inside[:failed] || 0) - length(@failures)} path={"#{@base}/usage?period=24h"}>
          failed in the last day
        </.more>
      </ul>
    </.titled_panel>
    """
  end

  attr :schedules, :list, required: true
  attr :base, :string, required: true
  attr :now, :any, required: true

  defp runs_next(assigns) do
    ~H"""
    <.titled_panel
      title="Runs next"
      icon="hero-calendar-days"
      icon_class="text-accent-cyan"
      path={"#{@base}/schedules"}
      data-role="runs-next"
    >
      <p :if={@schedules == []} class="px-4 py-6 text-sm text-muted-foreground">
        The schedules of this project are paused.
      </p>
      <ul :if={@schedules != []} class="divide-y">
        <.item
          :for={schedule <- @schedules}
          path={"#{@base}/schedules/#{schedule.id}/edit"}
          icon={cadence_icon(FlowSchedules.cadence(schedule).kind)}
          color="accent-cyan"
          name={schedule.flow.name}
          detail={Cadence.describe(FlowSchedules.cadence(schedule))}
          time={until(schedule.next_run_at, @now)}
          role="next"
        />
      </ul>
    </.titled_panel>
    """
  end

  attr :week, :map, required: true
  attr :path, :string, required: true

  defp week(assigns) do
    ~H"""
    <.titled_panel
      title="Flows, last 7 days"
      icon="hero-arrow-path"
      icon_class="text-accent-violet"
      path={@path}
      path_label="Usage"
      data-role="week"
    >
      <div class="flex items-end justify-between gap-4 p-4">
        <div>
          <p class="text-2xl font-semibold tabular-nums tracking-tight">
            {format_number(@week.total)}
            <span class="text-sm font-normal text-muted-foreground">
              {if @week.total == 1, do: "run", else: "runs"}
            </span>
          </p>
          <p class="mt-1 text-sm text-muted-foreground">
            <span class={@week.failed > 0 && "text-destructive"}>
              {format_number(@week.failed)} failed
            </span>
          </p>
        </div>
        <.mini_bars
          values={Enum.map(@week.moments, & &1.total)}
          label="Runs of each of the last 7 days"
          bar="w-3"
          class="h-14 gap-1 text-accent-violet"
        />
      </div>
    </.titled_panel>
    """
  end

  attr :spending, :map, required: true
  attr :limit, :map, required: true
  attr :path, :string, required: true

  defp spending_of_month(assigns) do
    ~H"""
    <.titled_panel
      title={"AI in #{Calendar.strftime(@spending.month, "%B")}"}
      icon="hero-sparkles"
      icon_class="text-accent-amber"
      path={@path}
      path_label="AI spending"
      data-role="month-spending"
    >
      <div class="p-4">
        <div class="flex items-end justify-between gap-4">
          <div>
            <p class="text-2xl font-semibold tabular-nums tracking-tight">
              {format_cost(@spending.total.cost)}
            </p>
            <p class="mt-1 text-sm text-muted-foreground">
              {format_number(@spending.total.calls)} {if @spending.total.calls == 1,
                do: "call",
                else: "calls"} to a model
            </p>
          </div>
          <.mini_bars
            values={@spending.days |> Enum.map(& &1.cost) |> Enum.take(-14)}
            label="What AI cost in each day"
            class="h-14 text-accent-amber"
          />
        </div>
        <.limit_bar :if={@limit} status={@limit} class="mt-4" />
      </div>
    </.titled_panel>
    """
  end

  attr :path, :string, required: true
  attr :icon, :string, required: true
  attr :color, :string, required: true
  attr :name, :string, required: true
  attr :detail, :string, required: true
  attr :time, :string, required: true
  attr :role, :string, required: true

  defp item(assigns) do
    ~H"""
    <li data-role={@role}>
      <.link
        navigate={@path}
        class="flex items-center gap-3 px-4 py-3 transition-colors hover:bg-accent/40"
      >
        <.icon_badge icon={@icon} color={@color} />
        <span class="min-w-0 flex-1">
          <span class="block truncate text-sm font-medium">{@name}</span>
          <span class="block truncate text-muted-caption">{@detail}</span>
        </span>
        <span class="shrink-0 text-xs text-muted-foreground">{@time}</span>
      </.link>
    </li>
    """
  end

  attr :count, :integer, required: true
  attr :path, :string, required: true
  slot :inner_block, required: true

  defp more(assigns) do
    ~H"""
    <li :if={@count > 0} class="px-4 py-2 text-xs">
      <.link navigate={@path} class="text-muted-foreground hover:text-foreground hover:underline">
        And {@count} more {render_slot(@inner_block)}
      </.link>
    </li>
    """
  end

  # What needs a person is above, and the numbers and the settings are in the menu
  defp areas do
    for area <- Areas.project(),
        area.key not in [:overview, :approvals, :usage, :settings],
        do: area
  end
end
