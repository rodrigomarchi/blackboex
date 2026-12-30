defmodule Blackboex.Agents.Engine do
  @moduledoc """
  Public entry point that every agent family facade delegates to. Validates the
  message, authorizes via the adapter, resolves the user, asks the adapter for the
  run_type + variant `input`, and enqueues the unified `Agents.KickoffWorker`.

  Two modes (`opts[:mode]`, default `:direct`):

    * `:direct` — straight to implementation (today's behavior); run_type is the
      adapter's `build_run_args` type (`:generation`/`:edit`/`:generate`/…).
    * `:plan` — produce a reviewable plan first; run_type is `:plan`. Only
      allowed for adapters that export `plan_pipeline/3` (and whose
      `supports_planning?/0`, if exported, returns true) — otherwise
      `{:error, :planning_unsupported}`.

  `approve_and_execute/4` is the leaf-subject approval entry: it approves a draft
  `Plan` and enqueues the execute run that consumes it (`input["approved_plan_id"]`).
  """

  alias Blackboex.AgentConversations
  alias Blackboex.AgentConversations.AgentRun
  alias Blackboex.Agents.ChainRunner
  alias Blackboex.Agents.KickoffWorker
  alias Blackboex.Agents.Session
  alias Blackboex.Plans
  alias Blackboex.Plans.Plan
  alias Blackboex.Repo

  @max_message_chars 10_000

  @interrupted_after_ms :timer.minutes(10)

  @leaf_adapters %{
    api: Blackboex.Agents.Adapters.Api,
    flow: Blackboex.Agents.Adapters.Flow,
    page: Blackboex.Agents.Adapters.Page,
    playground: Blackboex.Agents.Adapters.Playground
  }

  @type adapter :: module()
  @type subject :: struct()
  @type scope :: map()

  @spec start(adapter(), subject(), scope(), term(), keyword()) ::
          {:ok, Oban.Job.t()}
          | {:error,
             :invalid_message
             | :empty_message
             | :message_too_long
             | :unauthorized
             | :agent_busy
             | :planning_unsupported
             | term()}
  def start(adapter, subject, scope, message, opts \\ []) do
    with {:ok, message} <- normalize_message(message, opts),
         :ok <- adapter.authorize(:start, scope, subject),
         {:ok, user_id} <- scope_user_id(scope),
         :ok <- validate_mode(adapter, opts[:mode]),
         :ok <- ensure_idle(adapter, subject) do
      enqueue(adapter, subject, user_id, message, opts)
    end
  end

  @doc """
  Approves a leaf-subject draft `Plan` and enqueues the execute run that
  implements it. Returns the approved plan and the enqueued job.

  `opts[:markdown_body]` (the possibly user-edited plan body) is persisted on
  approval. The execute run's `run_type` is re-derived from the artifact's
  current state by the adapter, and `input["approved_plan_id"]` carries the plan.
  """
  @spec approve_and_execute(Plan.t(), scope(), map(), keyword()) ::
          {:ok, Plan.t(), Oban.Job.t()} | {:error, term()}
  def approve_and_execute(%Plan{} = plan, scope, user, opts \\ []) do
    with {:ok, adapter} <- leaf_adapter(plan.subject_type),
         subject when not is_nil(subject) <- load_subject_struct(adapter, plan) do
      run_approval_txn(adapter, subject, scope, plan, user, opts)
    else
      nil -> {:error, :subject_not_found}
      {:error, _reason} = err -> err
    end
  end

  @doc "Cancels a run and stops its work."
  @spec cancel(AgentRun.t()) :: {:ok, AgentRun.t()} | {:error, :terminal_run | Ecto.Changeset.t()}
  def cancel(%AgentRun{} = run) do
    with {:ok, canceled} <- AgentConversations.cancel_run(run) do
      Session.stop(run.id)
      {:ok, canceled}
    end
  end

  @doc """
  Ends the runs whose session died without a chance to do it, for example when the machine
  stopped. No run is this old: every adapter has a shorter timeout.
  """
  @spec end_interrupted_runs() :: :ok
  def end_interrupted_runs do
    for run <- AgentConversations.list_stale_runs(@interrupted_after_ms) do
      {:ok, adapter} = leaf_adapter(run.subject_type)
      ChainRunner.handle_interruption(%Session{run_id: run.id, adapter: adapter})
    end

    :ok
  end

  # Atomic: approve + enqueue in one transaction. If the enqueue conflicts
  # (`:agent_busy`) the approval rolls back, so a plan is never stranded
  # `:approved` holding the per-subject active slot with no run.
  defp run_approval_txn(adapter, subject, scope, plan, user, opts) do
    Repo.transaction(fn ->
      case approve_and_enqueue(adapter, subject, scope, plan, user, opts) do
        {:ok, approved, job} -> {approved, job}
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
    |> unwrap_transaction()
  end

  defp approve_and_enqueue(adapter, subject, scope, plan, user, opts) do
    with {:ok, approved} <- Plans.approve_plan(plan, user, approval_attrs(plan, opts)),
         {:ok, job} <-
           start(adapter, subject, scope, approved.user_message,
             approved_plan_id: approved.id,
             run_type: requested_run_type(plan)
           ) do
      {:ok, approved, job}
    end
  end

  defp unwrap_transaction({:ok, {approved, job}}), do: {:ok, approved, job}
  defp unwrap_transaction({:error, reason}), do: {:error, reason}

  # The execute run_type the plan was drafted for, stashed in the plan run's input
  # (see `maybe_stash_requested_run_type/3`). Kept for adapters with meaningful
  # run variants; the API adapter normalizes direct execution to :edit.
  defp requested_run_type(%Plan{run_id: run_id}) when is_binary(run_id) do
    case AgentConversations.get_run(run_id) do
      %AgentRun{input: %{"requested_run_type" => rt}} when is_binary(rt) -> safe_run_type(rt)
      _ -> nil
    end
  end

  defp requested_run_type(_plan), do: nil

  defp safe_run_type("generation"), do: :generation
  defp safe_run_type("generate"), do: :generate
  defp safe_run_type("edit"), do: :edit
  defp safe_run_type(_other), do: nil

  defp ensure_idle(adapter, subject) do
    case AgentConversations.get_active_run(adapter.subject_type(), subject.id) do
      nil -> :ok
      %AgentRun{} -> {:error, :agent_busy}
    end
  end

  # ── mode / run_type ────────────────────────────────────────────

  defp validate_mode(_adapter, mode) when mode in [nil, :direct], do: :ok

  defp validate_mode(adapter, :plan) do
    if planning_supported?(adapter), do: :ok, else: {:error, :planning_unsupported}
  end

  defp planning_supported?(adapter) do
    Code.ensure_loaded?(adapter) and function_exported?(adapter, :plan_pipeline, 3) and
      (not function_exported?(adapter, :supports_planning?, 0) or adapter.supports_planning?())
  end

  defp run_type_for_mode(:plan, _requested), do: :plan
  defp run_type_for_mode(_mode, requested), do: requested

  # ── enqueue ────────────────────────────────────────────────────

  defp enqueue(adapter, subject, user_id, message, opts) do
    %{run_type: requested_type, input: input} = adapter.build_run_args(subject, message, opts)

    run_type = run_type_for_mode(opts[:mode], requested_type)

    input =
      input
      |> maybe_put_approved_plan(opts[:approved_plan_id])
      |> maybe_stash_requested_run_type(opts[:mode], requested_type)

    args = %{
      "adapter" => to_string(adapter),
      "subject_type" => to_string(adapter.subject_type()),
      "subject_id" => subject.id,
      "organization_id" => subject.organization_id,
      "project_id" => subject.project_id,
      "user_id" => user_id,
      "run_type" => to_string(run_type),
      "trigger_message" => message,
      "input" => input
    }

    args
    |> KickoffWorker.new()
    |> Oban.insert()
    |> normalize_insert_result()
  end

  defp maybe_put_approved_plan(input, nil), do: input
  defp maybe_put_approved_plan(input, plan_id), do: Map.put(input, "approved_plan_id", plan_id)

  # When planning, remember the execute run_type the approval should run. Families
  # that derive generate-vs-edit from subject state may ignore it; the API adapter
  # currently normalizes execution to :edit.
  defp maybe_stash_requested_run_type(input, :plan, requested_type),
    do: Map.put(input, "requested_run_type", to_string(requested_type))

  defp maybe_stash_requested_run_type(input, _mode, _requested_type), do: input

  # ── approval helpers (leaf) ────────────────────────────────────

  defp leaf_adapter(subject_type) do
    case Map.fetch(@leaf_adapters, subject_type) do
      {:ok, adapter} -> {:ok, adapter}
      :error -> {:error, :not_a_leaf_subject}
    end
  end

  # Resolve the live artifact via the adapter, reusing the plan's anchoring run
  # (which carries the full org/project/subject scope every adapter's
  # `load_subject/1` may read — the API family needs `organization_id`).
  defp load_subject_struct(adapter, %Plan{run_id: run_id}) when is_binary(run_id) do
    case AgentConversations.get_run(run_id) do
      %AgentRun{} = run -> adapter.load_subject(run)
      _ -> nil
    end
  end

  defp load_subject_struct(_adapter, _plan), do: nil

  defp approval_attrs(%Plan{} = plan, opts) do
    %{markdown_body: opts[:markdown_body] || plan.markdown_body}
  end

  # ── message / scope ────────────────────────────────────────────

  defp normalize_message(message, opts) when is_binary(message) do
    case String.trim(message) do
      "" ->
        {:error, :empty_message}

      trimmed ->
        max = opts[:max_message_chars] || @max_message_chars
        if byte_size(trimmed) > max, do: {:error, :message_too_long}, else: {:ok, trimmed}
    end
  end

  defp normalize_message(_message, _opts), do: {:error, :invalid_message}

  defp scope_user_id(%{user: %{id: id}}) when not is_nil(id), do: {:ok, id}
  defp scope_user_id(%{user_id: id}) when not is_nil(id), do: {:ok, id}
  defp scope_user_id(_scope), do: {:error, :unauthorized}

  defp normalize_insert_result({:ok, %Oban.Job{conflict?: true}}), do: {:error, :agent_busy}
  defp normalize_insert_result(other), do: other
end
