defmodule BlackboexWeb.DashboardLive.Loader do
  @moduledoc "The assigns of the dashboard tabs, in the settings of organizations and projects."

  import Phoenix.Component, only: [assign: 2]

  alias Blackboex.Apis.DashboardQueries
  alias Blackboex.LLM
  alias Blackboex.Projects
  alias BlackboexWeb.Components.Shared.MonthNav

  @periods ~w(24h 7d 30d)
  @default_period "24h"

  @type tab :: :dashboard | :apis | :flows | :spending

  @spec init(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def init(socket) do
    assign(socket,
      base_path: "",
      period: @default_period,
      summary: nil,
      metrics: nil,
      month: nil
    )
  end

  @doc "Loads a tab. The URL says the period or the month, and if the numbers are of one project."
  @spec load(Phoenix.LiveView.Socket.t(), tab(), map()) :: Phoenix.LiveView.Socket.t()
  def load(socket, tab, params) do
    {base_path, project_ids} = scope(socket.assigns.current_scope, params)
    period = if params["period"] in @periods, do: params["period"], else: @default_period
    month = MonthNav.read_month(params["month"])

    socket
    |> assign(page_title: "Dashboard", base_path: base_path, period: period, month: month)
    |> assign(data(tab, project_ids, if(tab == :spending, do: month, else: period)))
  end

  defp scope(%{organization: org, project: project}, %{"project_slug" => _slug}),
    do: {"/orgs/#{org.slug}/projects/#{project.slug}", [project.id]}

  # A person sees here only the numbers and names of the projects they can enter
  defp scope(%{organization: org, user: user}, _params) do
    project_ids = org.id |> Projects.list_user_projects(user.id) |> Enum.map(& &1.id)
    {"/orgs/#{org.slug}", project_ids}
  end

  defp data(:dashboard, project_ids, _period),
    do: %{summary: DashboardQueries.overview_summary(project_ids)}

  defp data(:apis, project_ids, period),
    do: %{metrics: DashboardQueries.api_metrics(project_ids, period)}

  defp data(:flows, project_ids, period),
    do: %{metrics: DashboardQueries.flow_metrics(project_ids, period)}

  defp data(:spending, project_ids, month),
    do: %{metrics: LLM.spending_report(project_ids, month)}
end
