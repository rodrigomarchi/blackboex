defmodule Blackboex.AgentConversations.AgentEvent do
  @moduledoc """
  Unified, append-only event across all five families — the superset of the
  per-agent `*_events` columns (rich tool fields from the API agent + the
  delta/plan event types from the others).

  Events are immutable: there is no `updated_at`; never `Repo.update/1` an event.
  `event_type` is the union of every family's event vocabulary; `role` is
  nullable (`user`/`assistant`/`system`/`tool`). Sequence uniqueness per run is
  enforced by `agent_events_run_sequence_idx`; the facade assigns it under a
  run-level lock.
  """

  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  @event_types ~w(
    user_message system_message assistant_message
    tool_call tool_result code_snapshot guardrail_trigger error status_change
    plan_drafted plan_approved task_dispatched task_completed task_failed
    completed failed canceled
    content_delta definition_delta code_delta
  )a

  @roles ~w(user assistant system tool)a

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "agent_events" do
    field :sequence, :integer
    field :event_type, Ecto.Enum, values: @event_types
    field :role, Ecto.Enum, values: @roles
    field :content, :string
    field :tool_name, :string
    field :tool_input, :map
    field :tool_output, :map
    field :tool_success, :boolean
    field :tool_duration_ms, :integer
    field :code_snapshot, :string
    field :test_snapshot, :string
    field :input_tokens, :integer
    field :output_tokens, :integer
    field :cost_cents, :integer
    field :metadata, :map, default: %{}

    belongs_to :run, Blackboex.AgentConversations.AgentRun
    belongs_to :conversation, Blackboex.AgentConversations.AgentConversation

    field :inserted_at, :utc_datetime_usec, autogenerate: {DateTime, :utc_now, []}
  end

  @doc """
  Event changeset. `sequence` is assigned by the facade under a run lock; callers
  should not rely on supplying it.
  """
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(event, attrs) do
    event
    |> cast(attrs, [
      :run_id,
      :conversation_id,
      :sequence,
      :event_type,
      :role,
      :content,
      :tool_name,
      :tool_input,
      :tool_output,
      :tool_success,
      :tool_duration_ms,
      :code_snapshot,
      :test_snapshot,
      :input_tokens,
      :output_tokens,
      :cost_cents,
      :metadata
    ])
    |> validate_required([:run_id, :conversation_id, :sequence, :event_type])
    |> foreign_key_constraint(:run_id)
    |> foreign_key_constraint(:conversation_id)
    |> unique_constraint([:run_id, :sequence],
      name: :agent_events_run_sequence_idx,
      message: "sequence already taken for this run"
    )
  end

  @doc "Read-only admin changeset (Backpex). Delegates to `changeset/2`."
  @spec admin_changeset(t(), map(), map()) :: Ecto.Changeset.t()
  def admin_changeset(struct, attrs, _metadata), do: changeset(struct, attrs)

  @doc "Allowed event types (superset of all five families)."
  @spec event_types() :: [atom()]
  def event_types, do: @event_types

  @doc "Allowed roles."
  @spec roles() :: [atom()]
  def roles, do: @roles
end
