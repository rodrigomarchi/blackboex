defmodule Blackboex.AgentConversations do
  @moduledoc """
  Unified context for AI agent conversations across artifact families
  (api/flow/page/playground). The single replacement for `Blackboex.Conversations`,
  `Blackboex.PageConversations`, `Blackboex.FlowConversations`, and
  `Blackboex.PlaygroundConversations`.

  A conversation is the top-level container (≤ 1 active per subject; older threads
  archived). Runs are individual agent executions; events are append-only, ordered
  by `sequence` within a run. Everything is addressed by a `subject`:

      %{type: :api | :flow | :page | :playground,
        id: Ecto.UUID.t(), organization_id: Ecto.UUID.t(), project_id: Ecto.UUID.t()}
  """

  alias Blackboex.AgentConversations.AgentConversation
  alias Blackboex.AgentConversations.AgentConversationQueries, as: Q
  alias Blackboex.AgentConversations.AgentEvent
  alias Blackboex.AgentConversations.AgentRun
  alias Blackboex.Plans
  alias Blackboex.Plans.Plan
  alias Blackboex.Repo

  @type subject :: %{
          required(:type) => atom(),
          required(:id) => Ecto.UUID.t(),
          required(:organization_id) => Ecto.UUID.t(),
          required(:project_id) => Ecto.UUID.t()
        }

  # A subject addressed by just type + id (a superset of `subject()`).
  @type subject_ref :: %{
          required(:type) => atom(),
          required(:id) => Ecto.UUID.t(),
          optional(any()) => any()
        }

  # ── Conversations ──────────────────────────────────────────────

  @spec get_or_create_active_conversation(subject()) ::
          {:ok, AgentConversation.t()} | {:error, Ecto.Changeset.t()}
  def get_or_create_active_conversation(subject) do
    result =
      case get_active_conversation(subject) do
        nil -> insert_or_fetch_active(subject)
        conversation -> {:ok, conversation}
      end

    case result do
      {:error, %Ecto.Changeset{} = cs} -> recover_from_race(cs, subject)
      other -> other
    end
  end

  defp insert_or_fetch_active(subject) do
    %AgentConversation{}
    |> AgentConversation.changeset(conversation_attrs(subject))
    |> Repo.insert()
  end

  # TOCTOU: two concurrent workers can both see nil and race to insert. The
  # partial unique index catches the loser; refetch the winner.
  defp recover_from_race(changeset, subject) do
    if unique_active_violation?(changeset.errors) do
      case get_active_conversation(subject) do
        nil -> {:error, changeset}
        conv -> {:ok, conv}
      end
    else
      {:error, changeset}
    end
  end

  defp unique_active_violation?(errors) do
    Enum.any?(errors, fn {_field, {_msg, opts}} -> opts[:constraint] == :unique end)
  end

  @spec start_new_conversation(subject()) ::
          {:ok, AgentConversation.t()} | {:error, Ecto.Changeset.t()}
  def start_new_conversation(subject) do
    _ = archive_active_conversation(subject)

    %AgentConversation{}
    |> AgentConversation.changeset(conversation_attrs(subject))
    |> Repo.insert()
  end

  @spec archive_active_conversation(subject()) ::
          {:ok, AgentConversation.t()} | :noop | {:error, Ecto.Changeset.t()}
  def archive_active_conversation(subject) do
    case get_active_conversation(subject) do
      nil -> :noop
      conversation -> conversation |> AgentConversation.archive_changeset() |> Repo.update()
    end
  end

  @spec get_conversation(Ecto.UUID.t()) :: AgentConversation.t() | nil
  def get_conversation(id), do: Repo.get(AgentConversation, id)

  @spec get_active_conversation(subject_ref()) :: AgentConversation.t() | nil
  def get_active_conversation(%{type: type, id: id}) do
    type |> Q.active_conversation(id) |> Repo.one()
  end

  @spec increment_conversation_stats(AgentConversation.t(), keyword()) :: {non_neg_integer(), nil}
  def increment_conversation_stats(%AgentConversation{id: id}, increments) do
    id |> Q.increment_stats() |> Repo.update_all(inc: increments)
  end

  defp conversation_attrs(%{type: type, id: id, organization_id: org_id, project_id: project_id}) do
    base = %{subject_type: type, organization_id: org_id, project_id: project_id}

    case type do
      :api -> Map.put(base, :api_id, id)
      :flow -> Map.put(base, :flow_id, id)
      :page -> Map.put(base, :page_id, id)
      :playground -> Map.put(base, :playground_id, id)
    end
  end

  # ── Runs ───────────────────────────────────────────────────────

  @spec create_run(map()) :: {:ok, AgentRun.t()} | {:error, Ecto.Changeset.t()}
  def create_run(attrs) do
    %AgentRun{}
    |> AgentRun.changeset(attrs)
    |> Repo.insert()
  end

  @spec get_run(Ecto.UUID.t()) :: AgentRun.t() | nil
  def get_run(id), do: Repo.get(AgentRun, id)

  @spec get_run!(Ecto.UUID.t()) :: AgentRun.t()
  def get_run!(id), do: Repo.get!(AgentRun, id)

  @spec mark_run_running(AgentRun.t()) :: {:ok, AgentRun.t()} | {:error, Ecto.Changeset.t()}
  def mark_run_running(run) do
    with {:ok, updated} <- run |> AgentRun.start_changeset() |> Repo.update() do
      _ = maybe_transition_approved_plan(updated, :running)
      {:ok, updated}
    end
  end

  @spec complete_run(AgentRun.t(), map()) :: {:ok, AgentRun.t()} | {:error, Ecto.Changeset.t()}
  def complete_run(run, attrs) do
    now = DateTime.utc_now()
    duration = DateTime.diff(now, run.started_at || now, :millisecond)

    merged =
      attrs
      |> Map.put_new(:status, :completed)
      |> Map.merge(%{completed_at: now, duration_ms: duration})

    with {:ok, completed} <- run |> AgentRun.completion_changeset(merged) |> Repo.update() do
      _ = maybe_transition_approved_plan(completed, :done)
      {:ok, completed}
    end
  end

  @spec fail_run(AgentRun.t(), String.t()) :: {:ok, AgentRun.t()} | {:error, Ecto.Changeset.t()}
  def fail_run(run, reason) when is_binary(reason) do
    now = DateTime.utc_now()
    duration = DateTime.diff(now, run.started_at || now, :millisecond)

    with {:ok, failed} <-
           run
           |> AgentRun.completion_changeset(%{
             status: :failed,
             error_message: reason,
             completed_at: now,
             duration_ms: duration
           })
           |> Repo.update() do
      _ = maybe_transition_approved_plan(failed, {:failed, reason})
      {:ok, failed}
    end
  end

  @spec cancel_run(AgentRun.t()) ::
          {:ok, AgentRun.t()} | {:error, :terminal_run | Ecto.Changeset.t()}
  def cancel_run(%AgentRun{} = run) do
    Repo.transaction(fn ->
      case run.id |> Q.run_for_update() |> Repo.one() do
        nil ->
          Repo.rollback(:terminal_run)

        %AgentRun{status: :cancelled} = canceled ->
          canceled

        %AgentRun{status: status} when status in [:completed, :failed] ->
          Repo.rollback(:terminal_run)

        %AgentRun{} = locked ->
          cancel_locked_run(locked)
      end
    end)
  end

  defp cancel_locked_run(%AgentRun{} = run) do
    now = DateTime.utc_now()
    duration = DateTime.diff(now, run.started_at || now, :millisecond)

    canceled =
      run
      |> AgentRun.completion_changeset(%{
        status: :cancelled,
        error_message: "Canceled by user",
        completed_at: now,
        duration_ms: duration
      })
      |> update_or_rollback!()

    canceled
    |> append_event(%{
      event_type: :canceled,
      content: "Canceled by user",
      metadata: %{"status" => "cancelled", "reason" => "user_cancelled"}
    })
    |> unwrap_insert!()

    _ = maybe_transition_approved_plan(canceled, {:failed, "Canceled by user"})

    canceled
  end

  defp maybe_transition_approved_plan(
         %AgentRun{input: %{"approved_plan_id" => plan_id}},
         transition
       )
       when is_binary(plan_id) do
    case Repo.get(Plan, plan_id) do
      nil ->
        :ok

      %Plan{} = plan ->
        case apply_plan_transition(plan, transition) do
          {:ok, _plan} -> :ok
          {:error, _reason} -> :ok
        end
    end
  end

  defp maybe_transition_approved_plan(_run, _transition), do: :ok

  defp apply_plan_transition(plan, :running), do: Plans.mark_plan_running(plan)
  defp apply_plan_transition(plan, :done), do: Plans.mark_plan_done(plan)
  defp apply_plan_transition(plan, {:failed, reason}), do: Plans.mark_plan_failed(plan, reason)

  @spec touch_run(Ecto.UUID.t()) :: :ok
  def touch_run(run_id) do
    run_id |> Q.touch_run() |> Repo.update_all(set: [updated_at: DateTime.utc_now()])
    :ok
  end

  @doc "Adds what a call to the model used. A run that fails, or that somebody stops, also has a cost."
  @spec add_usage(Ecto.UUID.t(), map()) :: :ok
  def add_usage(run_id, usage) do
    increments = usage |> Map.take([:input_tokens, :output_tokens, :cost_micros]) |> Keyword.new()
    touch = [updated_at: DateTime.utc_now()]
    run_id |> Q.touch_run() |> Repo.update_all(inc: increments, set: touch)
    :ok
  end

  @doc "The run that did not end yet, if the subject has one."
  @spec get_active_run(atom(), Ecto.UUID.t()) :: AgentRun.t() | nil
  def get_active_run(subject_type, subject_id),
    do: subject_type |> Q.active_run(subject_id) |> Repo.one()

  @spec list_stale_runs(non_neg_integer()) :: [AgentRun.t()]
  def list_stale_runs(stale_after_ms) do
    cutoff = DateTime.add(DateTime.utc_now(), -stale_after_ms, :millisecond)
    cutoff |> Q.stale_runs() |> Repo.all()
  end

  @spec list_runs(Ecto.UUID.t(), keyword()) :: [AgentRun.t()]
  def list_runs(conversation_id, opts \\ []) do
    limit = Keyword.get(opts, :limit, 50)
    conversation_id |> Q.runs_for_conversation(limit) |> Repo.all()
  end

  # ── Events ─────────────────────────────────────────────────────

  @spec append_event(AgentRun.t(), map()) :: {:ok, AgentEvent.t()} | {:error, Ecto.Changeset.t()}
  def append_event(%AgentRun{id: run_id, conversation_id: conversation_id}, attrs) do
    attrs =
      attrs
      |> Map.put(:run_id, run_id)
      |> Map.put(:conversation_id, conversation_id)

    append_event_with_locked_run(run_id, attrs)
  end

  defp append_event_with_locked_run(run_id, attrs) do
    Repo.transaction(fn ->
      case run_id |> Q.run_for_update() |> Repo.one() do
        nil ->
          attrs |> Map.put_new(:sequence, 0) |> insert_event() |> unwrap_insert!()

        %AgentRun{} = run ->
          event_count = locked_event_count(run_id)
          sequence = max(run.event_count || 0, event_count)

          event = attrs |> Map.put(:sequence, sequence) |> insert_event() |> unwrap_insert!()

          next_event_count = Enum.max([run.event_count || 0, event_count, sequence + 1])
          run |> Ecto.Changeset.change(event_count: next_event_count) |> Repo.update!()

          event
      end
    end)
  end

  defp locked_event_count(run_id), do: run_id |> Q.event_count() |> Repo.one() || 0

  defp insert_event(attrs), do: %AgentEvent{} |> AgentEvent.changeset(attrs) |> Repo.insert()

  defp unwrap_insert!({:ok, event}), do: event
  defp unwrap_insert!({:error, reason}), do: Repo.rollback(reason)

  defp update_or_rollback!(changeset) do
    case Repo.update(changeset) do
      {:ok, struct} -> struct
      {:error, reason} -> Repo.rollback(reason)
    end
  end

  @spec list_events(Ecto.UUID.t(), keyword()) :: [AgentEvent.t()]
  def list_events(run_id, opts \\ []) do
    limit = Keyword.get(opts, :limit, 1000)
    run_id |> Q.events_for_run(limit) |> Repo.all()
  end

  @doc """
  The last events of the conversation that is open, oldest first. Options: `:limit` and `:types`, which are
  all when it is not given.
  """
  @spec list_active_conversation_events(subject_ref(), keyword()) :: [AgentEvent.t()]
  def list_active_conversation_events(subject, opts \\ []) do
    limit = Keyword.get(opts, :limit, 200)
    types = Keyword.get(opts, :types, :all)

    case get_active_conversation(subject) do
      nil ->
        []

      conversation ->
        conversation.id
        |> Q.last_events_for_conversation(limit, types)
        |> Repo.all()
        |> Enum.reverse()
    end
  end

  @said [:user_message, :completed, :assistant_message, :canceled, :failed, :status_change]

  @doc "What the model reads about the conversation: the last messages, and what became of each request."
  @spec thread_history(subject_ref(), keyword()) :: [%{role: String.t(), content: String.t()}]
  def thread_history(subject, opts \\ []) do
    limit = Keyword.get(opts, :limit, 20)

    subject
    |> list_active_conversation_events(limit: limit * 2, types: @said)
    |> Enum.flat_map(&event_to_history_message/1)
    |> Enum.take(-limit)
  end

  defp event_to_history_message(%{event_type: :user_message, content: content})
       when is_binary(content),
       do: [%{role: "user", content: content}]

  defp event_to_history_message(%{event_type: :completed, content: content})
       when is_binary(content),
       do: [%{role: "assistant", content: content}]

  defp event_to_history_message(%{event_type: :assistant_message, content: content})
       when is_binary(content),
       do: [%{role: "assistant", content: content}]

  # Without this, the model reads a request that was stopped as one that is still waiting
  defp event_to_history_message(%{event_type: :canceled}),
    do: [%{role: "assistant", content: "(The user stopped this request. Nothing changed.)"}]

  defp event_to_history_message(%{event_type: :failed}),
    do: [%{role: "assistant", content: "(This request failed. Nothing changed.)"}]

  # The content that the agent gets is the one without the change
  defp event_to_history_message(%{event_type: :status_change, content: "proposal_rejected"}),
    do: [%{role: "assistant", content: "(The user rejected this change. Nothing changed.)"}]

  defp event_to_history_message(%{event_type: :status_change, content: "plan_discarded"}),
    do: [%{role: "assistant", content: "(The user discarded the plan of this. Nothing changed.)"}]

  defp event_to_history_message(_), do: []
end
