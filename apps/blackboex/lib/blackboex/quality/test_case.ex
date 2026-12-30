defmodule Blackboex.Quality.TestCase do
  @moduledoc """
  What a flow receives, and what a good answer has.

  `answers` is what the outside answers, by step or by `step:tool`: a test never calls it.
  `request` is the webhook of the execution that the case came from, for the flows that read
  `state["request"]`.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Blackboex.FlowExecutions.Json
  alias Blackboex.Quality.Check

  @type t :: %__MODULE__{}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "quality_cases" do
    field :name, :string
    field :input, Json, default: %{}
    field :request, :map
    field :answers, :map, default: %{}
    embeds_many :checks, Check, on_replace: :delete

    belongs_to :flow, Blackboex.Flows.Flow
    belongs_to :project, Blackboex.Projects.Project
    belongs_to :created_by, Blackboex.Accounts.User, type: :id

    timestamps(type: :utc_datetime_usec)
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(test_case, attrs) do
    test_case
    |> cast(attrs, [:name, :input, :request, :answers])
    |> validate_required([:name])
    |> validate_length(:name, max: 200)
    |> cast_embed(:checks,
      required: true,
      required_message: "say what a good answer has"
    )
    |> validate_length(:checks, max: 20)
  end
end
