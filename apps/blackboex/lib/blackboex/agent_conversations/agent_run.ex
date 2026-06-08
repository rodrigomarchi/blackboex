defmodule Blackboex.AgentConversations.AgentRun do
  @moduledoc """
  Unified agent run across all five families, replacing the per-agent `*_runs`
  tables. `subject_type`/`subject_id` are denormalized from the conversation so
  runs can be listed by subject without a join. Variant per-agent payload lives
  in the `input`/`output` JSONB maps (e.g. `definition_before`/`final_code`).

  `user_id` is `ON DELETE RESTRICT`: a user with live runs cannot be deleted.
  """

  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  @subject_types ~w(api flow page playground project)a
  @run_types ~w(generation edit test_only doc_only generate plan execute)a
  @statuses ~w(pending running completed failed cancelled partial)a

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "agent_runs" do
    field :subject_type, Ecto.Enum, values: @subject_types
    field :subject_id, Ecto.UUID
    field :run_type, Ecto.Enum, values: @run_types
    field :status, Ecto.Enum, values: @statuses, default: :pending
    field :trigger_message, :string
    field :run_summary, :string
    field :error_message, :string
    field :iteration_count, :integer, default: 0
    field :event_count, :integer, default: 0
    field :input_tokens, :integer, default: 0
    field :output_tokens, :integer, default: 0
    field :cost_cents, :integer, default: 0
    field :model, :string
    field :fallback_model, :string
    field :started_at, :utc_datetime_usec
    field :completed_at, :utc_datetime_usec
    field :duration_ms, :integer
    field :input, :map, default: %{}
    field :output, :map, default: %{}

    belongs_to :conversation, Blackboex.AgentConversations.AgentConversation
    belongs_to :organization, Blackboex.Organizations.Organization
    belongs_to :project, Blackboex.Projects.Project
    belongs_to :user, Blackboex.Accounts.User, type: :id
    belongs_to :api_version, Blackboex.Apis.ApiVersion

    timestamps()
  end

  @doc "Create changeset for a new run."
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(run, attrs) do
    run
    |> cast(attrs, [
      :conversation_id,
      :subject_type,
      :subject_id,
      :organization_id,
      :project_id,
      :user_id,
      :run_type,
      :status,
      :trigger_message,
      :model,
      :fallback_model,
      :input
    ])
    |> validate_required([
      :conversation_id,
      :subject_type,
      :subject_id,
      :organization_id,
      :project_id,
      :user_id,
      :run_type
    ])
    |> validate_length(:trigger_message, max: 10_000)
    |> foreign_key_constraint(:conversation_id)
    |> foreign_key_constraint(:project_id)
    |> foreign_key_constraint(:user_id)
  end

  @doc "Marks the run as running and stamps `started_at`."
  @spec start_changeset(t()) :: Ecto.Changeset.t()
  def start_changeset(run) do
    change(run, status: :running, started_at: DateTime.utc_now())
  end

  @doc "Completion changeset: final status, summary, payload, metrics, timing."
  @spec completion_changeset(t(), map()) :: Ecto.Changeset.t()
  def completion_changeset(run, attrs) do
    run
    |> cast(attrs, [
      :status,
      :run_summary,
      :error_message,
      :output,
      :iteration_count,
      :event_count,
      :input_tokens,
      :output_tokens,
      :cost_cents,
      :completed_at,
      :duration_ms,
      :api_version_id
    ])
    |> validate_required([:status])
  end

  @doc "Metrics-only update (heartbeat / token accounting)."
  @spec metrics_changeset(t(), map()) :: Ecto.Changeset.t()
  def metrics_changeset(run, attrs) do
    cast(run, attrs, [
      :iteration_count,
      :event_count,
      :input_tokens,
      :output_tokens,
      :cost_cents,
      :started_at
    ])
  end

  @doc "Read-only admin changeset (Backpex). Delegates to `changeset/2`."
  @spec admin_changeset(t(), map(), map()) :: Ecto.Changeset.t()
  def admin_changeset(struct, attrs, _metadata), do: changeset(struct, attrs)

  @doc "Allowed run types."
  @spec run_types() :: [atom()]
  def run_types, do: @run_types

  @doc "Allowed statuses."
  @spec statuses() :: [atom()]
  def statuses, do: @statuses
end
