defmodule Blackboex.Settings.InstanceSetting do
  @moduledoc """
  Singleton row that records when the first-run setup was completed.

  Only one row may exist (id = 1, enforced by a CHECK constraint).
  """
  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  @primary_key {:id, :integer, autogenerate: false}
  schema "instance_settings" do
    field :setup_completed_at, :utc_datetime_usec

    timestamps(type: :utc_datetime_usec)
  end

  @spec changeset(t() | %__MODULE__{}, map()) :: Ecto.Changeset.t()
  def changeset(struct, attrs) do
    struct
    |> cast(attrs, [:setup_completed_at])
    |> validate_required([:setup_completed_at])
  end
end
