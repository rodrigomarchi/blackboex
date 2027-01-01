defmodule BlackboexWeb.UsageLive do
  @moduledoc """
  How much the flows and the APIs work, and what AI costs. Of one project, or of all the projects
  of the organization that the person can enter. A project also has its limits of AI here.
  """

  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.Shared.LinkTabs
  import BlackboexWeb.Components.Shared.MonthNav
  import BlackboexWeb.Components.Shared.PillLink
  import BlackboexWeb.UsageLive.Spending
  import BlackboexWeb.UsageLive.Work

  alias Blackboex.Flows
  alias Blackboex.LLM
  alias Blackboex.Policy
  alias Blackboex.Projects
  alias Blackboex.Projects.Project
  alias Blackboex.Usage
  alias BlackboexWeb.Areas

  @periods [
    {"24h", :day, "24 hours"},
    {"7d", :week, "7 days"},
    {"30d", :month, "30 days"}
  ]

  @impl true
  def mount(_params, _session, %{assigns: %{current_scope: scope}} = socket) do
    %{project: project, organization: org} = scope
    area = Areas.get(if project, do: :usage, else: :org_usage)
    projects = if project, do: [project], else: Projects.list_user_projects(org.id, scope.user.id)

    {:ok,
     assign(socket,
       page_title: "Usage",
       area: area,
       base: Areas.path(area, scope),
       project: project,
       projects: Map.new(projects, &{&1.id, &1}),
       timezone: BlackboexWeb.ViewerTimezone.get(socket),
       periods: @periods,
       can_limit?: project != nil and Policy.authorize?(:project_update, scope, org),
       editing: nil
     )}
  end

  @impl true
  def handle_params(params, _url, socket) do
    period =
      Enum.find_value(@periods, :week, fn {name, period, _label} ->
        name == params["period"] && period
      end)

    {:noreply, socket |> assign(period: period, month: read_month(params["month"])) |> load()}
  end

  defp load(%{assigns: %{live_action: action, projects: projects} = assigns} = socket) do
    ids = Map.keys(projects)

    report =
      case action do
        :flows -> Usage.flows(ids, assigns.period)
        :apis -> Usage.apis(ids, assigns.period)
        :spending -> LLM.spending_report(ids, assigns.month)
      end

    assign(socket, :report, report)
  end

  # ── Limits of AI spending ────────────────────────────────────

  @impl true
  def handle_event("edit_limit", params, %{assigns: %{project: %Project{} = project}} = socket) do
    case limited(project, params) do
      nil -> {:noreply, put_flash(socket, :error, "Flow not found.")}
      owner -> {:noreply, assign(socket, :editing, editing(owner))}
    end
  end

  def handle_event("edit_limit", _params, socket),
    do: {:noreply, put_flash(socket, :error, "The limits are only inside a project.")}

  def handle_event("close_limit", _params, socket),
    do: {:noreply, assign(socket, :editing, nil)}

  def handle_event(
        "save_limit",
        %{"limit" => dollars},
        %{assigns: %{editing: %{owner: owner} = editing}} = socket
      ) do
    case set_limit(owner, dollars) do
      {:ok, saved} ->
        project = if is_struct(saved, Project), do: saved, else: socket.assigns.project

        {:noreply,
         socket
         |> assign(editing: nil, project: project)
         |> load()
         |> put_flash(:info, "Limit saved.")}

      {:error, changeset} ->
        [{_field, {message, _options}} | _rest] = changeset.errors
        editing = %{editing | value: dollars, error: "It #{message}."}
        {:noreply, assign(socket, :editing, editing)}
    end
  end

  defp limited(project, %{"scope" => "project"}), do: project

  defp limited(project, %{"scope" => "flow", "id" => id}),
    do: Flows.get_project_flow(project.id, id)

  defp editing(owner) do
    %{
      owner: owner,
      name: owner.name,
      scope: if(is_struct(owner, Project), do: :project, else: :flow),
      saved: owner.ai_limit_micros != nil,
      value: owner.ai_limit_micros,
      error: nil
    }
  end

  defp set_limit(%Project{} = project, dollars),
    do: Projects.update_project(project, %{ai_limit_micros: dollars})

  defp set_limit(flow, dollars), do: Flows.set_ai_limit(flow, dollars)

  # ── Screen ───────────────────────────────────────────────────

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header icon={@area.icon} icon_class={"text-#{@area.color}"} title="Usage" />
    <.page>
      <div class="flex flex-wrap items-center justify-between gap-3">
        <.link_tabs tabs={tabs(@base)} active={@live_action} />
        <.month_nav :if={@live_action == :spending} month={@month} path={"#{@base}/spending"} />
        <nav :if={@live_action != :spending} class="flex gap-1" aria-label="Period">
          <.pill_link
            :for={{name, period, label} <- @periods}
            patch={"#{path_of(@base, @live_action)}?period=#{name}"}
            label={label}
            current={@period == period}
          />
        </nav>
      </div>

      <.spending
        :if={@live_action == :spending}
        report={@report}
        org_path={org_path(@current_scope)}
        project={@project}
        editing={@editing}
        can_limit?={@can_limit?}
      />
      <.work
        :if={@live_action != :spending}
        kind={@live_action}
        report={@report}
        period={@period}
        timezone={@timezone}
        projects={@projects}
        project={@project}
        org_path={org_path(@current_scope)}
      />
    </.page>
    """
  end

  defp tabs(base) do
    for {key, label, icon} <- [
          {:flows, "Flows", Areas.get(:flows).icon},
          {:apis, "APIs", Areas.get(:apis).icon},
          {:spending, "AI spending", "hero-currency-dollar"}
        ],
        do: %{key: key, label: label, icon: icon, path: path_of(base, key)}
  end

  defp path_of(base, :flows), do: base
  defp path_of(base, tab), do: "#{base}/#{tab}"
end
