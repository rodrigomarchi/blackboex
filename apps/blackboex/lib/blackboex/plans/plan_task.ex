defmodule Blackboex.Plans.PlanTask do
  @moduledoc """
  A review step inside a single-artifact `Plan`.

  Steps are ordered and immutable once the owning plan is approved. They are
  not dispatched individually; the approved plan drives one execute run for the
  owning artifact.
  """

  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  @max_title_chars 300

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "plan_tasks" do
    field :order, :integer
    field :title, :string
    field :acceptance_criteria, {:array, :string}, default: []

    belongs_to :plan, Blackboex.Plans.Plan

    timestamps(type: :utc_datetime_usec)
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(task, attrs) do
    task
    |> cast(attrs, [:plan_id, :order, :title, :acceptance_criteria])
    |> validate_required([:plan_id, :order, :title])
    |> validate_number(:order, greater_than_or_equal_to: 0)
    |> validate_length(:title, max: @max_title_chars)
    |> unique_constraint([:plan_id, :order])
    |> foreign_key_constraint(:plan_id)
  end

  @spec admin_changeset(t(), map(), map()) :: Ecto.Changeset.t()
  def admin_changeset(struct, attrs, _metadata), do: changeset(struct, attrs)
end
