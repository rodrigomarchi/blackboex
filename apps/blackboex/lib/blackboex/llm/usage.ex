defmodule Blackboex.LLM.Usage do
  @moduledoc """
  One call to a model: its tokens, its cost, and what asked for it.

  - `cost_micros` is in millionths of a dollar (`Blackboex.LLM.Cost`). It is 0 when nobody knows the
    price of the model
  - `flow_id` is the flow whose step asked, and `interface_id` the form or the chat that started it.
    The calls of the AI agents and of the documents have only the `operation`
  - `error` says why it failed (`Blackboex.LLM.Failure`), and is empty in a call that worked. Until
    the end of a call it is `interrupted`. The provider can charge for a call that failed
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Blackboex.LLM.Cost

  @type t :: %__MODULE__{}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "llm_usage" do
    field :provider, :string
    field :model, :string
    field :input_tokens, :integer, default: 0
    field :output_tokens, :integer, default: 0
    field :cost_micros, Cost, default: 0
    field :operation, :string
    field :duration_ms, :integer, default: 0
    field :error, :string

    belongs_to :user, Blackboex.Accounts.User, type: :id
    belongs_to :organization, Blackboex.Organizations.Organization
    belongs_to :project, Blackboex.Projects.Project
    belongs_to :api, Blackboex.Apis.Api
    belongs_to :flow, Blackboex.Flows.Flow
    belongs_to :interface, Blackboex.Interfaces.Interface

    timestamps(type: :utc_datetime_usec)
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(usage, attrs) do
    usage
    |> cast(attrs, [
      :user_id,
      :organization_id,
      :project_id,
      :provider,
      :model,
      :input_tokens,
      :output_tokens,
      :cost_micros,
      :operation,
      :api_id,
      :flow_id,
      :interface_id,
      :duration_ms,
      :error
    ])
    |> validate_required([:provider, :model, :operation, :project_id])
    |> foreign_key_constraint(:user_id)
    |> foreign_key_constraint(:organization_id)
    |> foreign_key_constraint(:api_id)
    |> foreign_key_constraint(:flow_id)
    |> foreign_key_constraint(:interface_id)
  end
end
