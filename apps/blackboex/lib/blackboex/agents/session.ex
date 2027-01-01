defmodule Blackboex.Agents.Session do
  @moduledoc """
  GenServer orchestrating a single agent run, generic across all families.

  Lifecycle:
  1. `Agents.KickoffWorker` creates the conversation + run, then starts this server.
  2. Checks the LLM circuit breaker.
  3. Runs `Agents.ChainRunner.run_chain/1` in `Task.Supervisor.async_nolink`.
  4. The adapter's pipeline streams tokens (→ `:agent_delta`).
  5. On success the adapter applies its artifact; on failure/timeout the run is
     marked failed and `:agent_run_failed` is broadcast.
  6. Terminates after completion.

  The pipeline can give something good before its end (`keep_partial/2`). It stays here, and not in
  the task, so a failure, a crash or the timeout ends the run with it and not with nothing.

  A run always ends: `terminate/2` ends it when a deploy or an error stops this process, and
  `Agents.Engine.end_interrupted_runs/0` ends the ones whose machine died.

  Ported AS-IS from the per-family Session (timeout / kill_task / async_nolink),
  parameterized by `adapter` (which supplies the timeout) and carrying only the
  `run_id` — the run + subject are re-fetched by the ChainRunner.
  """

  use GenServer

  require Logger

  alias Blackboex.AgentConversations
  alias Blackboex.Agents.ChainRunner
  alias Blackboex.LLM

  @type start_opts :: %{run_id: String.t(), adapter: module()}

  @type t :: %__MODULE__{
          run_id: String.t() | nil,
          adapter: module() | nil,
          task_ref: reference() | nil,
          task_pid: pid() | nil,
          timeout_timer: reference() | nil,
          partial: map() | nil
        }

  defstruct [:run_id, :adapter, :task_ref, :task_pid, :timeout_timer, :partial]

  # ── Client API ─────────────────────────────────────────────

  @spec start(start_opts()) :: DynamicSupervisor.on_start_child()
  def start(opts) do
    DynamicSupervisor.start_child(Blackboex.Agents.SessionSupervisor, {__MODULE__, opts})
  end

  @doc "Stops the work of a run that the person canceled."
  @spec stop(Ecto.UUID.t()) :: :ok
  def stop(run_id), do: GenServer.cast(via(run_id), :stop)

  @doc "Keeps the last good result of a run that did not end yet."
  @spec keep_partial(Ecto.UUID.t(), map()) :: :ok
  def keep_partial(run_id, result), do: GenServer.cast(via(run_id), {:partial, result})

  @doc false
  @spec start_link(start_opts()) :: GenServer.on_start()
  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: via(opts.run_id))
  end

  @spec child_spec(start_opts()) :: Supervisor.child_spec()
  def child_spec(opts) do
    %{
      id: {__MODULE__, opts.run_id},
      start: {__MODULE__, :start_link, [opts]},
      restart: :temporary,
      shutdown: 10_000
    }
  end

  # ── Server ─────────────────────────────────────────────────

  @impl true
  def init(opts) do
    # So that `terminate/2` runs in a deploy
    Process.flag(:trap_exit, true)
    state = %__MODULE__{run_id: opts.run_id, adapter: opts.adapter}
    send(self(), :start_chain)
    {:ok, state}
  end

  @impl true
  def handle_info(:start_chain, state) do
    if LLM.available?(AgentConversations.get_run!(state.run_id).project_id) do
      start_chain_execution(state)
    else
      ChainRunner.handle_circuit_open(state)
      {:stop, :normal, state}
    end
  end

  @impl true
  def handle_info({ref, {:ok, chain_result}}, %{task_ref: ref} = state) do
    Process.demonitor(ref, [:flush])
    cancel_timer(state.timeout_timer)
    ChainRunner.handle_chain_success(state, chain_result)
    {:stop, :normal, state}
  end

  @impl true
  def handle_info({ref, {:error, error}}, %{task_ref: ref} = state) do
    Process.demonitor(ref, [:flush])
    cancel_timer(state.timeout_timer)
    fail(state, error)
    {:stop, :normal, state}
  end

  @impl true
  def handle_info({:DOWN, ref, :process, _pid, reason}, %{task_ref: ref} = state) do
    cancel_timer(state.timeout_timer)
    fail(state, {:crashed, reason})
    {:stop, :normal, state}
  end

  @impl true
  def handle_info(:task_timeout, state) do
    Logger.warning("Agent task timeout for run #{state.run_id}")
    cancel_timer(state.timeout_timer)
    kill_task(state)
    minutes = div(state.adapter.timeout_ms(), 60_000)
    fail(state, "The agent did not finish in #{minutes} minutes")
    {:stop, :normal, state}
  end

  @impl true
  def handle_info(_msg, state), do: {:noreply, state}

  @impl true
  def handle_cast({:partial, result}, state), do: {:noreply, %{state | partial: result}}

  def handle_cast(:stop, state) do
    cancel_timer(state.timeout_timer)
    kill_task(state)
    {:stop, :normal, state}
  end

  @impl true
  def terminate(:normal, _state), do: :ok

  def terminate(_reason, state) do
    kill_task(state)

    if state.partial,
      do: fail(state, "The agent was interrupted"),
      else: ChainRunner.handle_interruption(state)
  end

  defp fail(%{partial: nil} = state, error), do: ChainRunner.handle_chain_failure(state, error)
  defp fail(state, error), do: ChainRunner.handle_partial(state, state.partial, error)

  # ── Chain execution ────────────────────────────────────────

  defp start_chain_execution(state) do
    run = Blackboex.AgentConversations.get_run!(state.run_id)
    {:ok, _} = Blackboex.AgentConversations.mark_run_running(run)

    task =
      Task.Supervisor.async_nolink(Blackboex.SandboxTaskSupervisor, fn ->
        ChainRunner.run_chain(state)
      end)

    timer = Process.send_after(self(), :task_timeout, state.adapter.timeout_ms())
    {:noreply, %{state | task_ref: task.ref, task_pid: task.pid, timeout_timer: timer}}
  end

  defp cancel_timer(nil), do: :ok
  defp cancel_timer(ref), do: Process.cancel_timer(ref)

  # async_nolink tasks otherwise survive the Session after timeout and can keep
  # LLM streams or DB resources open.
  defp kill_task(%{task_pid: nil}), do: :ok

  defp kill_task(%{task_pid: pid}) when is_pid(pid) do
    # The call to the model ends with it, and has the time to close its connection
    _ = Task.Supervisor.terminate_child(Blackboex.SandboxTaskSupervisor, pid)
    :ok
  end

  @spec via(String.t()) :: {:via, Registry, {Blackboex.Agents.SessionRegistry, String.t()}}
  defp via(run_id), do: {:via, Registry, {Blackboex.Agents.SessionRegistry, run_id}}
end
