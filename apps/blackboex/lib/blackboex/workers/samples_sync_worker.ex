defmodule Blackboex.Workers.SamplesSyncWorker do
  @moduledoc """
  Oban worker that brings the samples and the guide of a new version to the workspaces that
  exist. It runs once, when the server starts.
  """

  use Oban.Worker, queue: :analytics, max_attempts: 3

  alias Blackboex.Samples

  @impl Oban.Worker
  @spec perform(Oban.Job.t()) :: :ok
  def perform(%Oban.Job{}), do: Samples.sync_outdated()
end
