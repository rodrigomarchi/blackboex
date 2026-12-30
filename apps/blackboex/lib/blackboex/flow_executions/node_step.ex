defmodule Blackboex.FlowExecutions.NodeStep do
  @moduledoc """
  One step of an AI node. The kinds are:

  - `model`: the model answered, with text or with calls to tools
  - `tool`: a call that the model asked for. `target_type` and `target_id` are the API or the
    flow; without them the model called a tool that does not exist
  - `answer`: the answer of the model as fields

  Steps are saved as they happen, so a node that stops continues after its last step.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Blackboex.FlowExecutions.Json
  alias Blackboex.LLM.StoredMessage

  @type t :: %__MODULE__{}

  @kinds ~w(model tool answer)
  @statuses ~w(pending running completed failed)

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "node_steps" do
    field :position, :integer
    field :kind, :string
    field :status, :string
    field :text, :string
    field :message, StoredMessage, redact: true
    field :call_id, :string
    field :name, :string
    field :target_type, :string
    field :target_id, :binary_id
    field :needs_approval, :boolean, default: false
    field :arguments, Json
    field :result, Json
    field :error, :string
    field :input_tokens, :integer
    field :output_tokens, :integer
    field :cost_micros, :integer
    field :duration_ms, :integer

    belongs_to :node_execution, Blackboex.FlowExecutions.NodeExecution
    has_one :approval, Blackboex.Approvals.Approval

    timestamps(type: :utc_datetime_usec)
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(step, attrs) do
    step
    |> cast(attrs, [
      :position,
      :kind,
      :status,
      :text,
      :message,
      :call_id,
      :name,
      :target_type,
      :target_id,
      :needs_approval,
      :arguments,
      :result,
      :error,
      :input_tokens,
      :output_tokens,
      :cost_micros,
      :duration_ms
    ])
    |> validate_required([:node_execution_id, :position, :kind, :status])
    |> validate_inclusion(:kind, @kinds)
    |> validate_inclusion(:status, @statuses)
    |> unique_constraint([:node_execution_id, :position])
  end
end
