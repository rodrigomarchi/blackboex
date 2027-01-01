defmodule Blackboex.FlowExecutions.FlowExecution do
  @moduledoc """
  Schema for flow executions. Tracks individual runs of a flow.

  - `definition` is the flow as it was when the execution started. It is not loaded by default.
  - `lease_until`: while it is in the future, one process is running the execution.
  - `recoveries` counts the times that process died and another one had to continue.
  - `schedule_id` is the schedule that started it, and `interface_id` the form or the
    chat. In a chat, `conversation_id` joins the ones of the same conversation.
  - `failed_execution_id` is the execution whose failure started this one.
  - `kind`: a `run` does the work of the flow. A `node` is the test of one node, a `fix` the test
    of a definition that is not saved, and a `case` a test of quality. Only a `run` is part of the
    history of the flow.
  - `answers` is what the outside answers in a test, see `Blackboex.FlowExecutor.Rehearsal`. It is
    not loaded by default.
  - `source_execution_id` is the execution whose data this one uses, and `target_node_id` the
    node it runs again from, or the only one it tests.
  - `allowed_nodes`: nodes that can call the outside in the test of a fix.
  - `parent_execution_id` and `parent_node_id` are the sub-flow node that started it.
  """

  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}
  @valid_statuses ~w(pending running completed failed halted)
  @kinds ~w(run node fix case)

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "flow_executions" do
    field :status, :string, default: "pending"
    field :input, Blackboex.FlowExecutions.Json, default: %{}
    field :output, Blackboex.FlowExecutions.Json
    field :shared_state, Blackboex.FlowExecutions.Json, default: %{}
    field :error, :string
    field :definition, :map, load_in_query: false
    field :answers, :map, load_in_query: false, default: %{}
    field :lease_until, :utc_datetime_usec
    field :recoveries, :integer, default: 0
    field :kind, :string, default: "run"
    field :target_node_id, :string
    field :allowed_nodes, {:array, :string}, default: []
    field :parent_node_id, :string
    field :wait_event_type, :string
    field :started_at, :utc_datetime_usec
    field :finished_at, :utc_datetime_usec
    field :duration_ms, :integer

    field :conversation_id, :binary_id

    belongs_to :flow, Blackboex.Flows.Flow
    belongs_to :organization, Blackboex.Organizations.Organization
    belongs_to :project, Blackboex.Projects.Project
    belongs_to :parent_execution, __MODULE__
    belongs_to :failed_execution, __MODULE__
    belongs_to :source_execution, __MODULE__
    belongs_to :schedule, Blackboex.FlowSchedules.FlowSchedule
    belongs_to :interface, Blackboex.Interfaces.Interface

    has_many :node_executions, Blackboex.FlowExecutions.NodeExecution

    timestamps(type: :utc_datetime_usec)
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(execution, attrs) do
    execution
    |> cast(attrs, [
      :flow_id,
      :organization_id,
      :project_id,
      :status,
      :input,
      :output,
      :shared_state,
      :error,
      :definition,
      :parent_execution_id,
      :parent_node_id,
      :failed_execution_id,
      :kind,
      :answers,
      :source_execution_id,
      :target_node_id,
      :schedule_id,
      :interface_id,
      :conversation_id,
      :wait_event_type,
      :started_at,
      :finished_at,
      :duration_ms
    ])
    |> validate_required([:flow_id, :organization_id, :project_id, :status])
    |> validate_inclusion(:status, @valid_statuses)
    |> validate_inclusion(:kind, @kinds)
    |> foreign_key_constraint(:flow_id)
    |> foreign_key_constraint(:organization_id)
    |> unique_constraint([:parent_execution_id, :parent_node_id])
  end
end
