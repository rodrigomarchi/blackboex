defmodule BlackboexWeb.PromEx do
  @moduledoc """
  PromEx configuration for BlackBoex.

  Configures web runtime plugins and custom plugins for API invocation and LLM
  metrics. Core Ecto and Oban metrics live in `Blackboex.PromEx` so they start
  before `Blackboex.Repo` and `Oban`.
  """

  use PromEx, otp_app: :blackboex_web

  alias BlackboexWeb.PromEx.Plugins.ApiMetrics
  alias BlackboexWeb.PromEx.Plugins.LlmMetrics

  @impl true
  @spec plugins() :: [module() | {module(), keyword()}]
  def plugins do
    [
      PromEx.Plugins.Application,
      PromEx.Plugins.Beam,
      {PromEx.Plugins.Phoenix, router: BlackboexWeb.Router, endpoint: BlackboexWeb.Endpoint},
      PromEx.Plugins.PhoenixLiveView,
      ApiMetrics,
      LlmMetrics
    ]
  end

  @impl true
  @spec dashboards() :: [{atom(), String.t()}]
  def dashboards do
    [
      {:prom_ex, "application.json"},
      {:prom_ex, "beam.json"},
      {:prom_ex, "phoenix.json"},
      {:prom_ex, "phoenix_live_view.json"}
    ]
  end

  @impl true
  @spec dashboard_assigns() :: keyword()
  def dashboard_assigns do
    [
      datasource_id: "prometheus",
      default_selected_interval: "30s"
    ]
  end
end
