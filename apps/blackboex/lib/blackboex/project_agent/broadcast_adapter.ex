defmodule Blackboex.ProjectAgent.BroadcastAdapter do
  @moduledoc ~S"""
  Uniform broadcast contract over the unified `Blackboex.Agents` runtime (all
  families — api/flow/page/playground), translating its terminal run broadcasts
  into a single LiveView-facing message shape on `"project_plan:#{plan.id}"`:

      {:project_task_completed, %{plan_id: plan_id, task_id: task_id,
                                   status: :completed | :failed,
                                   error: String.t() | nil}}

  ## Verified per-surface terminal contracts

  | artifact_type | topic | terminal tuples (current code paths) |
  |---------------|-------|--------------------------------------|
  | `"api"`         | `agent:run:#{run_id}` (unified) | `{:agent_run_completed, %{run_id, ...}}` / `{:agent_run_failed, %{run_id, reason}}` |
  | `"flow"`        | `agent:run:#{run_id}` (unified) | `{:agent_run_completed, %{run_id, ...}}` / `{:agent_run_failed, %{run_id, reason}}` |
  | `"page"`        | `agent:run:#{run_id}` (unified) | `{:agent_run_completed, %{run_id, ...}}` / `{:agent_run_failed, %{run_id, reason}}` |
  | `"playground"`  | `agent:run:#{run_id}` (unified) | `{:agent_run_completed, %{run_id, ...}}` / `{:agent_run_failed, %{run_id, reason}}` |

  Every family broadcasts its terminal `:agent_run_completed` / `:agent_run_failed`
  on the unified per-run topic `agent:run:#{run_id}`; this adapter subscribes there
  for all artifact types.

  ## Idempotency

  `handle_terminal/4` is idempotent on `task.status`: a second call when the
  task is already terminal is a no-op (no DB write, no broadcast, no
  `PlanRunnerWorker` re-enqueue). Restart-safe under Oban retries.

  ## Listener pattern

  M5 ships **option (b) — Poll-only / runner re-entry**: the
  `PlanRunnerWorker` calls `subscribe/2` to register intent for tooling /
  future listeners, but advancement is driven by callers invoking
  `handle_terminal/4` directly when the per-artifact agent completes (the
  per-artifact agents broadcast on PubSub; a future M-N optimization may
  spin a `BroadcastListener` GenServer per task to translate broadcasts in
  real time). For v1 the public seam is `handle_terminal/4` — tests and
  the integration test in M8 drive it directly. Idempotency + Oban retries
  keep this restart-safe.
  """

  require Logger

  alias Blackboex.AgentConversations
  alias Blackboex.Agents.Topics
  alias Blackboex.LogSanitizer
  alias Blackboex.Plans
  alias Blackboex.Plans.{Plan, PlanTask}
  alias Blackboex.ProjectAgent.PlanRunnerWorker

  @typedoc "Translated terminal status from any of the four surfaces."
  @type terminal_status :: :completed | :failed

  @typedoc "Result of `translate_message/2`."
  @type translation :: {:terminal, terminal_status(), term() | nil} | :ignore

  @project_plan_topic "project_plan:"
  @generic_task_error "Task failed. Please try again."

  @doc """
  Subscribes the calling process to the matching per-artifact topic so it
  can receive the surface's native terminal tuple. Idempotent at the
  `Phoenix.PubSub` level — repeated subscriptions for the same topic from
  the same process are a no-op.

  Returns `:ok` always; subscription failures are folded into `:ok` to
  match the contract used by every existing per-artifact broadcaster.
  """
  @spec subscribe(PlanTask.t(), Plan.t()) :: :ok
  def subscribe(%PlanTask{} = task, %Plan{} = plan) do
    case Phoenix.PubSub.subscribe(Blackboex.PubSub, topic_for(task, plan)) do
      :ok -> :ok
      {:error, _} -> :ok
    end
  end

  @doc """
  Returns the per-artifact PubSub topic this task's child Run broadcasts on.

  Prefer `topic_for/2` when a plan is available. For `"page"` tasks,
  `topic_for/2` derives the organization from the owning project and ignores
  caller-controlled task params.
  """
  # All families are migrated to the unified runtime → the run topic
  # `agent:run:#{child_run_id}` carries the terminal broadcast for every type.
  @spec topic_for(PlanTask.t()) :: String.t()
  def topic_for(%PlanTask{child_run_id: run_id})
      when is_binary(run_id) do
    Topics.run_topic(run_id)
  end

  @doc """
  Returns the per-artifact topic using the plan's trusted project scope.
  """
  @spec topic_for(PlanTask.t(), Plan.t()) :: String.t()
  def topic_for(%PlanTask{} = task, %Plan{}), do: topic_for(task)

  @doc """
  Translates a raw per-surface terminal tuple into the uniform
  `{:terminal, :completed | :failed, error_or_nil}` shape, or `:ignore`
  for non-terminal / unrelated messages.

  Only messages whose embedded `:run_id` matches `task.child_run_id` are
  translated; everything else returns `:ignore`.
  """
  # Multi-clause: each surface's terminal tuple is one head; the message's
  # `run_id` must equal the task's `child_run_id` (matched via the shared `id`).
  # Every family now speaks the unified runtime vocabulary
  # (`:agent_run_completed`/`:agent_run_failed`); the per-family `:agent_*`/
  # `:run_*` tuples are gone.
  @spec translate_message(term(), PlanTask.t()) :: translation()
  def translate_message({:agent_run_completed, %{run_id: id}}, %PlanTask{child_run_id: id}),
    do: {:terminal, :completed, nil}

  def translate_message({:agent_run_failed, %{run_id: id, reason: reason}}, %PlanTask{
        child_run_id: id
      }),
      do: {:terminal, :failed, reason}

  def translate_message({:agent_run_failed, %{run_id: id}}, %PlanTask{child_run_id: id}),
    do: {:terminal, :failed, nil}

  def translate_message(_message, %PlanTask{}), do: :ignore

  @doc """
  Marks the task terminal in the DB, re-broadcasts the uniform
  `:project_task_completed` message on `"project_plan:#{"<plan.id>"}"`,
  and re-enqueues `PlanRunnerWorker` for the plan to advance.

  Idempotent on `task.status`: if the task is already terminal, returns
  `:ok` without DB writes, broadcast, or worker enqueue.
  """
  @spec handle_terminal(PlanTask.t(), Plan.t(), terminal_status(), term() | nil) :: :ok
  def handle_terminal(%PlanTask{} = task, %Plan{} = plan, status, error)
      when status in [:completed, :failed] do
    fresh = Plans.get_task!(task.id)

    if terminal?(fresh.status) do
      :ok
    else
      _ = mark_task(fresh, status, error)
      _ = append_task_event(plan, fresh, status, error)
      broadcast_uniform(plan, fresh, status, error)
      enqueue_advance(plan)
      :ok
    end
  end

  @spec append_task_event(Plan.t(), PlanTask.t(), terminal_status(), term() | nil) :: :ok
  defp append_task_event(%Plan{run_id: nil}, _task, _status, _error), do: :ok

  defp append_task_event(%Plan{run_id: run_id}, %PlanTask{} = task, status, error) do
    case AgentConversations.get_run(run_id) do
      nil ->
        :ok

      run ->
        event_type = if status == :completed, do: :task_completed, else: :task_failed

        content =
          case status do
            :completed -> "Task completed: #{task.title}"
            :failed -> "Task failed: #{task.title}"
          end

        _ =
          AgentConversations.append_event(run, %{
            event_type: event_type,
            content: content,
            metadata: task_event_metadata(task, status, error)
          })

        :ok
    end
  end

  @spec mark_task(PlanTask.t(), terminal_status(), term() | nil) ::
          {:ok, PlanTask.t()} | {:error, Ecto.Changeset.t()}
  defp mark_task(task, :completed, _error), do: Plans.mark_task_done(task)

  defp mark_task(task, :failed, error) do
    Plans.mark_task_failed(task, format_error(error))
  end

  @spec broadcast_uniform(Plan.t(), PlanTask.t(), terminal_status(), term() | nil) :: :ok
  defp broadcast_uniform(%Plan{id: plan_id}, %PlanTask{id: task_id}, status, error) do
    payload = %{
      plan_id: plan_id,
      task_id: task_id,
      status: status,
      error: broadcast_error(status, error)
    }

    case Phoenix.PubSub.broadcast(
           Blackboex.PubSub,
           @project_plan_topic <> plan_id,
           {:project_task_completed, payload}
         ) do
      :ok -> :ok
      {:error, _} -> :ok
    end
  end

  @spec enqueue_advance(Plan.t()) :: :ok
  defp enqueue_advance(%Plan{id: plan_id}) do
    %{"plan_id" => plan_id}
    |> PlanRunnerWorker.new()
    |> Oban.insert()
    |> case do
      {:ok, _} -> :ok
      {:error, _} -> :ok
    end
  end

  @spec terminal?(String.t()) :: boolean()
  defp terminal?(status), do: status in ~w(done failed skipped)

  defp task_event_metadata(%PlanTask{} = task, status, error) do
    metadata = %{
      "task_id" => task.id,
      "task_order" => task.order,
      "artifact_type" => task.artifact_type,
      "action" => task.action
    }

    case status do
      :failed -> Map.put(metadata, "error", format_error(error))
      :completed -> metadata
    end
  end

  defp broadcast_error(:failed, error), do: format_error(error)
  defp broadcast_error(:completed, _error), do: nil

  @spec format_error(term()) :: String.t()
  defp format_error(nil), do: "task failed"

  defp format_error(error) when is_binary(error) do
    if technical_error_string?(error), do: @generic_task_error, else: error
  end

  defp format_error(error) do
    Logger.warning("ProjectAgent child task failed: #{LogSanitizer.sanitize(error)}")
    @generic_task_error
  end

  defp technical_error_string?(error) do
    String.contains?(error, ["%{", "#Ecto.", "#DBConnection.", "{:", "sk-"]) or
      String.starts_with?(error, ["LLM call failed:", "LLM stream failed:"])
  end
end
