defmodule Blackboex.Conversations do
  @moduledoc """
  Context for managing agent conversations, runs, and events.

  Conversations are the top-level container (1:1 with an API).
  Runs represent individual agent executions within a conversation.
  Events are atomic actions persisted for full observability and analysis.
  """

  alias Blackboex.Conversations.{Conversation, ConversationQueries, Event, Run}
  alias Blackboex.Repo

  # ── Conversations ──────────────────────────────────────────────

  @spec get_or_create_conversation(String.t(), String.t(), String.t()) ::
          {:ok, Conversation.t()} | {:error, Ecto.Changeset.t()}
  def get_or_create_conversation(api_id, organization_id, project_id) do
    case Repo.get_by(Conversation, api_id: api_id) do
      nil ->
        insert_conversation(api_id, organization_id, project_id)

      conversation ->
        {:ok, conversation}
    end
  end

  defp insert_conversation(api_id, organization_id, project_id) do
    %Conversation{}
    |> Conversation.changeset(%{
      api_id: api_id,
      organization_id: organization_id,
      project_id: project_id
    })
    |> Repo.insert()
    |> recover_conversation_race(api_id)
  end

  defp recover_conversation_race({:ok, _conversation} = ok, _api_id), do: ok

  defp recover_conversation_race({:error, %Ecto.Changeset{} = changeset} = error, api_id) do
    if unique_api_violation?(changeset.errors) do
      case Repo.get_by(Conversation, api_id: api_id) do
        %Conversation{} = conversation -> {:ok, conversation}
        nil -> error
      end
    else
      error
    end
  end

  defp unique_api_violation?(errors) do
    Enum.any?(errors, fn
      {_field, {_message, opts}} -> Keyword.get(opts, :constraint) == :unique
      _other -> false
    end)
  end

  @spec get_conversation(String.t()) :: Conversation.t() | nil
  def get_conversation(id), do: Repo.get(Conversation, id)

  @spec get_conversation_by_api(String.t()) :: Conversation.t() | nil
  def get_conversation_by_api(api_id), do: Repo.get_by(Conversation, api_id: api_id)

  @spec update_conversation_stats(Conversation.t(), map()) ::
          {:ok, Conversation.t()} | {:error, Ecto.Changeset.t()}
  def update_conversation_stats(conversation, attrs) do
    conversation
    |> Conversation.stats_changeset(attrs)
    |> Repo.update()
  end

  @spec increment_conversation_stats(Conversation.t(), keyword()) ::
          {non_neg_integer(), nil}
  def increment_conversation_stats(%Conversation{id: id}, increments) do
    id
    |> ConversationQueries.increment_stats()
    |> Repo.update_all(inc: increments)
  end

  # ── Runs ───────────────────────────────────────────────────────

  @spec create_run(map(), Ecto.UUID.t() | nil) ::
          {:ok, Run.t()} | {:error, Ecto.Changeset.t()}
  def create_run(attrs, pre_id \\ nil) do
    base = if pre_id, do: %Run{id: pre_id}, else: %Run{}

    base
    |> Run.changeset(attrs)
    |> Repo.insert()
  end

  @spec get_run(String.t()) :: Run.t() | nil
  def get_run(id), do: Repo.get(Run, id)

  @spec get_run!(String.t()) :: Run.t()
  def get_run!(id), do: Repo.get!(Run, id)

  @spec complete_run(Run.t(), map()) :: {:ok, Run.t()} | {:error, Ecto.Changeset.t()}
  def complete_run(run, attrs) do
    now = DateTime.utc_now()
    duration = DateTime.diff(now, run.started_at || now, :millisecond)

    run
    |> Run.completion_changeset(Map.merge(attrs, %{completed_at: now, duration_ms: duration}))
    |> Repo.update()
  end

  @spec cancel_run(Run.t()) :: {:ok, Run.t()} | {:error, :terminal_run | Ecto.Changeset.t()}
  def cancel_run(%Run{} = run) do
    transaction_result =
      Repo.transaction(fn ->
        case run.id |> ConversationQueries.run_for_update() |> Repo.one() do
          nil ->
            Repo.rollback(:terminal_run)

          %Run{status: "cancelled"} = cancelled ->
            cancelled

          %Run{status: status} when status in ["completed", "failed", "partial"] ->
            Repo.rollback(:terminal_run)

          %Run{} = locked_run ->
            cancel_locked_run(locked_run)
        end
      end)

    case transaction_result do
      {:ok, cancelled} -> {:ok, cancelled}
      {:error, reason} -> {:error, reason}
    end
  end

  defp cancel_locked_run(%Run{} = run) do
    now = DateTime.utc_now()
    duration = DateTime.diff(now, run.started_at || now, :millisecond)

    cancelled =
      run
      |> Run.completion_changeset(%{
        status: "cancelled",
        error_summary: "Canceled by user",
        completed_at: now,
        duration_ms: duration
      })
      |> update_or_rollback!()

    cancelled
    |> cancellation_event_attrs()
    |> append_event()
    |> unwrap_insert!()

    cancelled
  end

  defp cancellation_event_attrs(%Run{} = run) do
    %{
      run_id: run.id,
      conversation_id: run.conversation_id,
      event_type: "status_change",
      content: "cancelled",
      metadata: %{"status" => "cancelled", "reason" => "user_cancelled"}
    }
  end

  @spec update_run_metrics(Run.t(), map()) :: {:ok, Run.t()} | {:error, Ecto.Changeset.t()}
  def update_run_metrics(run, attrs) do
    run
    |> Run.metrics_changeset(attrs)
    |> Repo.update()
  end

  @spec touch_run(String.t()) :: :ok
  def touch_run(run_id) do
    run_id
    |> ConversationQueries.touch_run()
    |> Repo.update_all(set: [updated_at: DateTime.utc_now()])

    :ok
  end

  @spec list_runs(String.t(), keyword()) :: [Run.t()]
  def list_runs(conversation_id, opts \\ []) do
    limit = Keyword.get(opts, :limit, 50)

    conversation_id
    |> ConversationQueries.runs_for_conversation(limit)
    |> Repo.all()
  end

  @spec list_stale_runs(non_neg_integer()) :: [Run.t()]
  def list_stale_runs(stale_after_ms \\ 120_000) do
    cutoff = DateTime.add(DateTime.utc_now(), -stale_after_ms, :millisecond)

    cutoff
    |> ConversationQueries.stale_runs()
    |> Repo.all()
  end

  # ── Events ─────────────────────────────────────────────────────

  @spec append_event(map()) :: {:ok, Event.t()} | {:error, Ecto.Changeset.t()}
  def append_event(attrs) do
    attrs = normalize_event_attrs(attrs)

    case Map.get(attrs, :run_id) do
      nil -> insert_event(attrs)
      run_id -> append_event_with_locked_run(run_id, attrs)
    end
  end

  @spec list_events(String.t(), keyword()) :: [Event.t()]
  def list_events(run_id, opts \\ []) do
    limit = Keyword.get(opts, :limit, 1000)

    run_id
    |> ConversationQueries.events_for_run(limit)
    |> Repo.all()
  end

  @spec next_sequence(String.t()) :: non_neg_integer()
  def next_sequence(run_id) do
    event_count =
      run_id
      |> ConversationQueries.event_count()
      |> Repo.one() || 0

    case Repo.get(Run, run_id) do
      %Run{event_count: run_event_count} when is_integer(run_event_count) ->
        max(run_event_count, event_count)

      _other ->
        event_count
    end
  end

  defp append_event_with_locked_run(run_id, attrs) do
    transaction_result =
      Repo.transaction(fn ->
        case run_id |> ConversationQueries.run_for_update() |> Repo.one() do
          nil ->
            attrs
            |> Map.put_new(:sequence, 0)
            |> insert_event()
            |> unwrap_insert!()

          %Run{} = run ->
            event_count = locked_event_count(run_id)
            sequence = max(run.event_count || 0, event_count)

            event =
              attrs
              |> Map.put(:sequence, sequence)
              |> insert_event()
              |> unwrap_insert!()

            next_event_count = Enum.max([run.event_count || 0, event_count, sequence + 1])

            run
            |> Run.metrics_changeset(%{event_count: next_event_count})
            |> Repo.update!()

            event
        end
      end)

    case transaction_result do
      {:ok, event} -> {:ok, event}
      {:error, reason} -> {:error, reason}
    end
  end

  defp locked_event_count(run_id) do
    run_id
    |> ConversationQueries.event_count()
    |> Repo.one() || 0
  end

  defp insert_event(attrs) do
    %Event{}
    |> Event.changeset(attrs)
    |> Repo.insert()
  end

  defp unwrap_insert!({:ok, event}), do: event
  defp unwrap_insert!({:error, reason}), do: Repo.rollback(reason)

  defp update_or_rollback!(changeset) do
    case Repo.update(changeset) do
      {:ok, struct} -> struct
      {:error, reason} -> Repo.rollback(reason)
    end
  end

  @event_keys %{
    "run_id" => :run_id,
    "conversation_id" => :conversation_id,
    "event_type" => :event_type,
    "sequence" => :sequence,
    "role" => :role,
    "content" => :content,
    "tool_name" => :tool_name,
    "tool_input" => :tool_input,
    "tool_output" => :tool_output,
    "tool_success" => :tool_success,
    "tool_duration_ms" => :tool_duration_ms,
    "code_snapshot" => :code_snapshot,
    "test_snapshot" => :test_snapshot,
    "input_tokens" => :input_tokens,
    "output_tokens" => :output_tokens,
    "cost_cents" => :cost_cents,
    "metadata" => :metadata
  }

  defp normalize_event_attrs(attrs) when is_map(attrs) do
    Enum.reduce(attrs, %{}, fn
      {key, value}, acc when is_binary(key) ->
        case Map.fetch(@event_keys, key) do
          {:ok, atom_key} -> Map.put(acc, atom_key, value)
          :error -> acc
        end

      {key, value}, acc ->
        Map.put(acc, key, value)
    end)
  end
end
