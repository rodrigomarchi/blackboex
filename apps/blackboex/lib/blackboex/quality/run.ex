defmodule Blackboex.Quality.Run do
  @moduledoc "All the cases of a flow, tried on one version of it."

  use Ecto.Schema

  @type t :: %__MODULE__{}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "quality_runs" do
    field :version, :integer
    field :status, Ecto.Enum, values: [:running, :completed], default: :running
    field :total, :integer
    field :passed, :integer, default: 0
    field :cost_micros, :integer, default: 0
    field :finished_at, :utc_datetime_usec

    belongs_to :flow, Blackboex.Flows.Flow
    belongs_to :project, Blackboex.Projects.Project
    belongs_to :created_by, Blackboex.Accounts.User, type: :id
    has_many :results, Blackboex.Quality.Result

    timestamps(type: :utc_datetime_usec)
  end
end
