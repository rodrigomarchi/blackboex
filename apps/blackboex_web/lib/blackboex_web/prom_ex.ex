defmodule BlackboexWeb.PromEx do
  @moduledoc """
  PromEx configuration for BlackBoex.

  Configures built-in plugins (Application, BEAM, Phoenix, LiveView, Ecto,
  Oban) and custom plugins for API invocation and LLM metrics.
  """

  use PromEx, otp_app: :blackboex_web

  alias BlackboexWeb.PromEx.Plugins.ApiMetrics
  alias BlackboexWeb.PromEx.Plugins.LlmMetrics

  @impl true
  def plugins do
    base = [
      PromEx.Plugins.Application,
      PromEx.Plugins.Beam,
      {PromEx.Plugins.Phoenix, router: BlackboexWeb.Router, endpoint: BlackboexWeb.Endpoint},
      PromEx.Plugins.PhoenixLiveView,
      {PromEx.Plugins.Ecto, repos: [Blackboex.Repo]},
      ApiMetrics,
      LlmMetrics
    ]

    # The Oban plugin polls the Repo from a TelemetryPoller process that has no
    # Ecto sandbox checkout in tests, producing DBConnection.OwnershipError
    # noise. Skip it when explicitly disabled via config (set in test.exs).
    prom_ex_config = Application.get_env(:blackboex_web, __MODULE__, [])

    if Keyword.get(prom_ex_config, :skip_oban_plugin, false) do
      base
    else
      base ++ [{PromEx.Plugins.Oban, oban_supervisors: [Oban]}]
    end
  end

  @impl true
  def dashboards do
    [
      {:prom_ex, "application.json"},
      {:prom_ex, "beam.json"},
      {:prom_ex, "phoenix.json"},
      {:prom_ex, "phoenix_live_view.json"},
      {:prom_ex, "ecto.json"},
      {:prom_ex, "oban.json"}
    ]
  end

  @impl true
  def dashboard_assigns do
    [
      datasource_id: "prometheus",
      default_selected_interval: "30s"
    ]
  end
end
