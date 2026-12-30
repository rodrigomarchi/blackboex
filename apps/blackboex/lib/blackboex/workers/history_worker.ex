defmodule Blackboex.Workers.HistoryWorker do
  @moduledoc "Oban worker that deletes the history older than each project keeps, and then the files that nothing uses, each hour."

  use Oban.Worker,
    queue: :analytics,
    max_attempts: 1,
    unique: [period: :infinity, states: [:available, :scheduled, :retryable]]

  alias Blackboex.Files
  alias Blackboex.History

  @impl Oban.Worker
  @spec perform(Oban.Job.t()) :: :ok
  def perform(%Oban.Job{}) do
    History.prune()
    Files.clean()
  end
end
