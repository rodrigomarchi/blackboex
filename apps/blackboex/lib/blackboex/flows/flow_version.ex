defmodule Blackboex.Flows.FlowVersion do
  @moduledoc """
  A flow as it was after a change. `origin` says what changed it:

  - `created`: the flow began with this definition
  - `edited`: a person saved it in the editor
  - `ai`: a person accepted what the agent proposed
  - `restored`: a person went back to an earlier version
  - `copied`: it came from another project or from a file (`Blackboex.Flows.Transfer`)
  - `sample`: an update of Blackboex brought a new version of a sample flow
  """

  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}
  @origins ~w(created edited ai restored copied sample)

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "flow_versions" do
    field :number, :integer
    field :definition, :map
    field :origin, :string
    field :summary, :string

    belongs_to :flow, Blackboex.Flows.Flow
    belongs_to :created_by, Blackboex.Accounts.User, type: :id

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(version, attrs) do
    version
    |> cast(attrs, [:flow_id, :number, :definition, :origin, :summary, :created_by_id])
    |> validate_required([:flow_id, :number, :definition, :origin])
    |> validate_inclusion(:origin, @origins)
    |> unique_constraint([:flow_id, :number])
    |> foreign_key_constraint(:flow_id)
  end
end
