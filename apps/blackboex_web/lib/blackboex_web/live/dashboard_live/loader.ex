defmodule BlackboexWeb.DashboardLive.Loader do
  @moduledoc "The assigns of the dashboard tabs, in the settings of organizations and projects."

  import Phoenix.Component, only: [assign: 2]

  alias Blackboex.Apis.DashboardQueries
  alias BlackboexWeb.DashboardLive.Scope

  @periods ~w(24h 7d 30d)
  @default_period "24h"

  @type tab :: :dashboard | :apis | :flows | :llm

  @spec init(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def init(socket) do
    assign(socket,
      scope: nil,
      base_path: "",
      period: @default_period,
      summary: nil,
      metrics: nil,
      series: []
    )
  end

  @doc "Loads a tab. The URL says the period, and if the numbers are of the project."
  @spec load(Phoenix.LiveView.Socket.t(), tab(), map()) :: Phoenix.LiveView.Socket.t()
  def load(socket, tab, params) do
    scope = Scope.from_socket(socket, params)
    period = if params["period"] in @periods, do: params["period"], else: @default_period

    socket
    |> assign(
      page_title: "Dashboard",
      scope: scope,
      base_path: base_path(scope, socket.assigns.current_scope),
      period: period
    )
    |> assign(data(tab, scope, period))
  end

  defp base_path(nil, _current), do: ""

  defp base_path(scope, current),
    do: Scope.base_path(scope, current.organization, current.project)

  defp data(:dashboard, scope, _period), do: %{summary: DashboardQueries.overview_summary(scope)}
  defp data(:apis, scope, period), do: %{metrics: DashboardQueries.api_metrics(scope, period)}
  defp data(:flows, scope, period), do: %{metrics: DashboardQueries.flow_metrics(scope, period)}

  defp data(:llm, scope, period) do
    %{
      metrics: DashboardQueries.llm_metrics(scope, period),
      series: DashboardQueries.llm_usage_series(scope, period)
    }
  end
end
