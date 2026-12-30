defmodule Blackboex.Quality.Result do
  @moduledoc """
  How one case went in a run. `checks` are the ones of the case at that time, with what each one
  found. An `error` means that there was no answer to check, or no AI to check it.
  """

  use Ecto.Schema

  alias Blackboex.FlowExecutions.Json
  alias Blackboex.Quality.Check

  @type t :: %__MODULE__{}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "quality_results" do
    field :status, Ecto.Enum, values: [:waiting, :passed, :failed, :error], default: :waiting
    field :output, Json
    field :error, :string
    field :cost_micros, :integer, default: 0
    field :duration_ms, :integer
    embeds_many :checks, Check, on_replace: :delete

    belongs_to :run, Blackboex.Quality.Run
    belongs_to :case, Blackboex.Quality.TestCase
    belongs_to :execution, Blackboex.FlowExecutions.FlowExecution

    timestamps(type: :utc_datetime_usec)
  end
end
