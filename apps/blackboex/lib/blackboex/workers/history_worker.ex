defmodule Blackboex.Workers.HistoryWorker do
  @moduledoc """
  Oban worker that deletes, each hour, what nobody needs: the history older than each project keeps,
  the files that nothing uses, the old activity, and the logins and invitations that expired.
  """

  use Oban.Worker,
    queue: :analytics,
    max_attempts: 1,
    unique: [period: :infinity, states: [:available, :scheduled, :retryable]]

  alias Blackboex.Accounts
  alias Blackboex.Audit
  alias Blackboex.Files
  alias Blackboex.History
  alias Blackboex.Organizations

  @impl Oban.Worker
  @spec perform(Oban.Job.t()) :: :ok
  def perform(%Oban.Job{}) do
    History.prune()
    Files.clean()
    Audit.prune()
    Accounts.delete_old_tokens()
    Organizations.delete_old_invitations()
  end
end
