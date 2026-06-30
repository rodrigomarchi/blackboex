defmodule Blackboex.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  alias Blackboex.Telemetry.Events

  @impl true
  @spec prep_stop(term()) :: term()
  def prep_stop(state) do
    Blackboex.Apis.Registry.shutdown()
    state
  end

  @impl true
  def start(_type, _args) do
    attach_telemetry_handlers()

    children = [
      # Vault MUST start before Repo — Cloak.Ecto field types call the vault
      # on load/save, so any schema read before the vault is up would crash.
      Blackboex.Vault,
      Blackboex.PromEx,
      Blackboex.Repo,
      {Oban, Application.fetch_env!(:blackboex, Oban)},
      {DNSCluster, query: Application.get_env(:blackboex, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Blackboex.PubSub},
      {Task.Supervisor, name: Blackboex.TaskSupervisor},
      {Task.Supervisor, name: Blackboex.SandboxTaskSupervisor},
      {Task.Supervisor, name: Blackboex.LoggingSupervisor, max_children: 1000},
      Blackboex.Apis.Registry,
      Blackboex.LLM.CircuitBreaker,
      # Unified agent runtime (Blackboex.Agents.*) — shared by every family.
      {Registry, keys: :unique, name: Blackboex.Agents.SessionRegistry},
      {DynamicSupervisor,
       name: Blackboex.Agents.SessionSupervisor, strategy: :one_for_one, max_children: 200}
    ]

    Supervisor.start_link(children, strategy: :one_for_one, name: Blackboex.Supervisor)
  end

  defp attach_telemetry_handlers do
    # `LLM.Operation` emits canonical Blackboex LLM metrics after usage normalization.
    # Translating ReqLLM's lower-level event here would double-count wrapped provider calls.
    :telemetry.attach(
      "blackboex-ecto-pool-saturation",
      [:blackboex, :repo, :query, :stop],
      &__MODULE__.handle_ecto_query/4,
      %{}
    )
  end

  @pool_saturation_threshold_ms 50

  @doc false
  @spec handle_ecto_query([atom()], map(), map(), map()) :: :ok
  def handle_ecto_query(_event, measurements, _metadata, _config) do
    queue_time_ms =
      Map.get(measurements, :queue_time, 0) |> System.convert_time_unit(:native, :millisecond)

    if queue_time_ms > @pool_saturation_threshold_ms do
      Events.emit_pool_saturation(%{queue_time_ms: queue_time_ms})
    end

    :ok
  end
end
