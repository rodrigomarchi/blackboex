defmodule Blackboex.PromEx do
  @moduledoc """
  PromEx configuration for core Blackboex metrics.

  This module starts before `Blackboex.Repo` and `Oban` so their init events are
  captured by the PromEx dashboards.
  """

  use PromEx, otp_app: :blackboex

  @ecto_metric_prefix [:blackboex_web, :prom_ex, :ecto]
  @oban_metric_prefix [:blackboex_web, :prom_ex, :oban]

  @impl true
  @spec plugins() :: [module() | {module(), keyword()}]
  def plugins do
    base = [
      {PromEx.Plugins.Ecto, repos: [Blackboex.Repo], metric_prefix: @ecto_metric_prefix}
    ]

    if skip_oban_plugin?() do
      base
    else
      base ++
        [
          {PromEx.Plugins.Oban, oban_supervisors: [Oban], metric_prefix: @oban_metric_prefix}
        ]
    end
  end

  @impl true
  @spec dashboards() :: [{atom(), String.t()}]
  def dashboards do
    [
      {:prom_ex, "ecto.json"},
      {:prom_ex, "oban.json"}
    ]
  end

  @impl true
  @spec dashboard_assigns() :: keyword()
  def dashboard_assigns do
    [
      datasource_id: "prometheus",
      default_selected_interval: "30s",
      ecto_metric_prefix: Enum.join(@ecto_metric_prefix, "_"),
      oban_metric_prefix: Enum.join(@oban_metric_prefix, "_")
    ]
  end

  defp skip_oban_plugin? do
    :blackboex
    |> Application.get_env(__MODULE__, [])
    |> Keyword.get(:skip_oban_plugin, false)
  end
end
