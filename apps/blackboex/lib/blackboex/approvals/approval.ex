defmodule Blackboex.Approvals.Approval do
  @moduledoc """
  A decision that a flow waits for: an approval node, or a tool that an AI node wants to use.

  `payload` is what the person decides about. `node_step_id` is the call to the tool.
  A `cancelled` approval belongs to a flow that ended before the decision.

  With a `token`, it also has a page of its own, where a person without an account decides and
  writes their name (`decided_by_name`).
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Blackboex.FlowExecutions.Json

  @type t :: %__MODULE__{}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "approvals" do
    field :title, :string
    field :message, :string
    field :payload, Json
    field :status, :string, default: "pending"
    field :note, :string
    field :token, :string
    field :decided_by_name, :string
    field :decided_at, :utc_datetime_usec
    field :expires_at, :utc_datetime_usec

    belongs_to :organization, Blackboex.Organizations.Organization
    belongs_to :project, Blackboex.Projects.Project
    belongs_to :flow_execution, Blackboex.FlowExecutions.FlowExecution
    belongs_to :node_execution, Blackboex.FlowExecutions.NodeExecution
    belongs_to :node_step, Blackboex.FlowExecutions.NodeStep
    belongs_to :decided_by, Blackboex.Accounts.User, type: :id

    timestamps(type: :utc_datetime_usec)
  end

  @doc "What the flow asks. The ids come from the flow that runs, never from a form."
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(approval, attrs) do
    approval
    |> cast(attrs, [:title, :message, :payload, :expires_at])
    |> update_change(:title, &String.slice(&1, 0, 200))
    |> validate_required([
      :title,
      :organization_id,
      :project_id,
      :flow_execution_id,
      :node_execution_id
    ])
    |> unique_constraint([:node_execution_id, :node_step_id])
  end

  @doc "What a person of the team writes."
  @spec decision_changeset(t(), map()) :: Ecto.Changeset.t()
  def decision_changeset(approval, attrs) do
    approval
    |> cast(attrs, [:note])
    |> validate_length(:note, max: 2_000)
  end

  @doc "What a person without an account writes, who must say their name."
  @spec visitor_changeset(t(), map()) :: Ecto.Changeset.t()
  def visitor_changeset(approval, attrs) do
    approval
    |> decision_changeset(attrs)
    |> cast(attrs, [:decided_by_name])
    |> validate_required(:decided_by_name, message: "Is required")
    |> validate_length(:decided_by_name, max: 100)
  end

  @spec new_token() :: String.t()
  def new_token, do: 24 |> :crypto.strong_rand_bytes() |> Base.url_encode64()
end
