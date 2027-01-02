defmodule Blackboex.FlowExecutions.NodeExecution do
  @moduledoc """
  Schema for node executions. Tracks individual node runs within a flow execution.

  `output` is what the node returned: `"output"`, `"state"` and, for a condition, `"branch"`.
  An execution that stopped continues from it.

  `undone`: when the flow failed after this node, if its undo worked, and `undo_error` is why it
  did not. Nil when there was nothing to undo.

  `reused`: the result is a copy from the execution that this one runs again.
  """

  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}
  @valid_statuses ~w(pending running completed failed skipped halted)

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "node_executions" do
    field :node_id, :string
    field :node_type, :string
    field :status, :string, default: "pending"
    field :output, Blackboex.FlowExecutions.Json
    field :wait_event_type, :string
    field :wait_until, :utc_datetime_usec
    field :error, :string
    field :undone, :boolean
    field :undo_error, :string
    field :reused, :boolean, default: false
    field :started_at, :utc_datetime_usec
    field :finished_at, :utc_datetime_usec
    field :duration_ms, :integer

    # Approvals and executions of other flows. The node runs again when one of them ends
    field :waits_on, {:array, :binary_id}, default: []

    belongs_to :flow_execution, Blackboex.FlowExecutions.FlowExecution
    has_many :steps, Blackboex.FlowExecutions.NodeStep
    has_many :approvals, Blackboex.Approvals.Approval

    timestamps(type: :utc_datetime_usec)
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(node_execution, attrs) do
    node_execution
    |> cast(attrs, [
      :flow_execution_id,
      :node_id,
      :node_type,
      :status,
      :output,
      :wait_event_type,
      :wait_until,
      :waits_on,
      :error,
      :undone,
      :undo_error,
      :started_at,
      :finished_at,
      :duration_ms
    ])
    |> validate_required([:flow_execution_id, :node_id, :node_type, :status])
    |> validate_inclusion(:status, @valid_statuses)
    |> foreign_key_constraint(:flow_execution_id)
    |> unique_constraint([:flow_execution_id, :node_id])
  end
end
