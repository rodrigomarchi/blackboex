defmodule Blackboex.Workers.QualityWorker do
  @moduledoc """
  Runs one case of quality of a flow. It has its own queue, so that many cases never delay the work
  of the flows.
  """

  use Oban.Worker, queue: :quality, max_attempts: 20

  alias Blackboex.Quality

  @spec enqueue(Ecto.UUID.t()) :: {:ok, Oban.Job.t()} | {:error, Ecto.Changeset.t()}
  def enqueue(result_id), do: %{result_id: result_id} |> new() |> Oban.insert()

  @impl Oban.Worker
  @spec perform(Oban.Job.t()) :: :ok | {:snooze, pos_integer()}
  def perform(%Oban.Job{args: %{"result_id" => id}}) do
    with :running <- Quality.run_case(id), do: {:snooze, 10}
  end
end
