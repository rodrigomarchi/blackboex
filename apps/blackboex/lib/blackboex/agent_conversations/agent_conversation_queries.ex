defmodule Blackboex.AgentConversations.AgentConversationQueries do
  @moduledoc """
  Composable query builders for the unified `AgentConversation` / `AgentRun` /
  `AgentEvent` schemas. Pure query construction — no `Repo.*` calls.

  Subjects are addressed by `(subject_type, subject_id)`; `subject_id` is the
  STORED generated column on `agent_conversations` and a denormalized column on
  `agent_runs`.
  """

  import Ecto.Query, warn: false

  alias Blackboex.AgentConversations.AgentConversation
  alias Blackboex.AgentConversations.AgentEvent
  alias Blackboex.AgentConversations.AgentRun

  @spec active_conversation(atom(), Ecto.UUID.t()) :: Ecto.Query.t()
  def active_conversation(subject_type, subject_id) do
    from(c in AgentConversation,
      where:
        c.subject_type == ^subject_type and c.subject_id == ^subject_id and c.status == :active
    )
  end

  @spec increment_stats(Ecto.UUID.t()) :: Ecto.Query.t()
  def increment_stats(conversation_id) do
    from(c in AgentConversation, where: c.id == ^conversation_id)
  end

  @spec runs_for_conversation(Ecto.UUID.t(), pos_integer()) :: Ecto.Query.t()
  def runs_for_conversation(conversation_id, limit) do
    from(r in AgentRun,
      where: r.conversation_id == ^conversation_id,
      order_by: [desc: r.inserted_at],
      limit: ^limit
    )
  end

  @spec active_run(atom(), Ecto.UUID.t()) :: Ecto.Query.t()
  def active_run(subject_type, subject_id) do
    from(r in AgentRun,
      where: r.subject_type == ^subject_type and r.subject_id == ^subject_id,
      where: r.status in [:pending, :running],
      order_by: [desc: r.inserted_at],
      limit: 1
    )
  end

  @spec run_for_update(Ecto.UUID.t()) :: Ecto.Query.t()
  def run_for_update(run_id) do
    from(r in AgentRun, where: r.id == ^run_id, lock: "FOR UPDATE")
  end

  @spec touch_run(Ecto.UUID.t()) :: Ecto.Query.t()
  def touch_run(run_id) do
    from(r in AgentRun, where: r.id == ^run_id)
  end

  @spec stale_runs(DateTime.t()) :: Ecto.Query.t()
  def stale_runs(cutoff) do
    from(r in AgentRun,
      where: r.status in [:pending, :running],
      where: r.updated_at < ^cutoff
    )
  end

  @spec events_for_run(Ecto.UUID.t(), pos_integer()) :: Ecto.Query.t()
  def events_for_run(run_id, limit) do
    from(e in AgentEvent,
      where: e.run_id == ^run_id,
      order_by: [asc: e.sequence],
      limit: ^limit
    )
  end

  @spec events_for_conversation(Ecto.UUID.t(), pos_integer()) :: Ecto.Query.t()
  def events_for_conversation(conversation_id, limit) do
    from(e in AgentEvent,
      where: e.conversation_id == ^conversation_id,
      order_by: [asc: e.inserted_at, asc: e.sequence],
      limit: ^limit
    )
  end

  @spec recent_events_for_subject(atom(), Ecto.UUID.t(), pos_integer()) :: Ecto.Query.t()
  def recent_events_for_subject(subject_type, subject_id, limit) do
    from(e in AgentEvent,
      join: r in AgentRun,
      on: e.run_id == r.id,
      where: r.subject_type == ^subject_type and r.subject_id == ^subject_id,
      order_by: [asc: r.inserted_at, asc: e.sequence],
      limit: ^limit
    )
  end

  @spec event_count(Ecto.UUID.t()) :: Ecto.Query.t()
  def event_count(run_id) do
    from(e in AgentEvent, where: e.run_id == ^run_id, select: count(e.id))
  end
end
