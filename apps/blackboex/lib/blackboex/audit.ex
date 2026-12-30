defmodule Blackboex.Audit do
  @moduledoc """
  The activity of an organization: who did what, and when. Only what changes who can come in, what
  is open to others, secrets, settings, and what is gone. Each edit is not here: flows, APIs and
  pages show their own.

  Each context records what it did with `record/3`, right after it. `track/1` says once who works in
  this process, where the user becomes known. `Actions` has everything that can be recorded.
  """

  alias Blackboex.Accounts.User
  alias Blackboex.Audit.{Actions, AuditLog, AuditQueries, Thing}
  alias Blackboex.Csv
  alias Blackboex.Repo

  @page_size 50
  @personal_days 365

  @type filters :: %{
          optional(:user_id) => integer() | :server | nil,
          optional(:group) => Actions.group() | nil,
          optional(:days) => pos_integer() | nil
        }

  defdelegate groups, to: Actions
  defdelegate group(action), to: Actions
  defdelegate words(action), to: Actions

  # ── Record ───────────────────────────────────────────────────

  @doc "Who works in this process: `:user_id` and `:ip_address`. Keeps what is not given."
  @spec track(keyword()) :: :ok
  def track(who) do
    Process.put(__MODULE__, Keyword.merge(tracked(), who))
    :ok
  end

  @doc "Runs the function without recording, for what the server makes by itself."
  @spec without((-> result)) :: result when result: term()
  def without(fun) do
    before = tracked()
    track(off: true)

    try do
      fun.()
    after
      Process.put(__MODULE__, before)
    end
  end

  @doc """
  Records what was done to the thing, and returns the first argument, so it goes at the end of a
  pipe. An error records nothing. In a transaction, it goes away with it.

  `:by` is the user, when they are not logged in yet. `:detail` is a short text for people, and
  `:name` replaces the name of the thing. Never put a secret in them.
  """
  @spec record(result, String.t(), keyword()) :: result when result: term()
  def record(result, action, opts \\ [])

  def record({:ok, thing} = result, action, opts) do
    record(thing, action, opts)
    result
  end

  def record({:error, _reason} = error, _action, _opts), do: error

  def record(%_{} = thing, action, opts) do
    _known = Actions.group(action)
    who = tracked()

    if not Keyword.get(who, :off, false) do
      %AuditLog{
        action: action,
        user_id: user_id(opts[:by], who),
        ip_address: who[:ip_address],
        detail: opts[:detail]
      }
      |> struct!(Thing.describe(thing))
      |> then(&if(opts[:name], do: %{&1 | name: opts[:name]}, else: &1))
      |> Repo.insert!()
    end

    thing
  end

  defp user_id(%User{id: id}, _who), do: id
  defp user_id(nil, who), do: who[:user_id]

  defp tracked, do: Process.get(__MODULE__, [])

  # ── Read ─────────────────────────────────────────────────────

  @doc "One page of the activity of an organization, the newest first."
  @spec list(Ecto.UUID.t(), filters(), pos_integer()) :: [AuditLog.t()]
  def list(organization_id, filters \\ %{}, page \\ 1) do
    import Ecto.Query, only: [limit: 2, offset: 2]

    organization_id
    |> query(filters)
    |> limit(@page_size)
    |> offset(^((page - 1) * @page_size))
    |> Repo.all()
  end

  @doc "How many of each group, without the filter of the group. `:all` has the sum."
  @spec counts(Ecto.UUID.t(), filters()) :: %{(Actions.group() | :all) => non_neg_integer()}
  def counts(organization_id, filters \\ %{}) do
    by_action =
      organization_id
      |> AuditQueries.visible()
      |> AuditQueries.filter(Map.delete(filters, :group))
      |> AuditQueries.count_by_action()
      |> Repo.all()

    none = Map.new([:all | groups()], &{&1, 0})

    Enum.reduce(by_action, none, fn {action, count}, counts ->
      counts |> Map.update!(group(action), &(&1 + count)) |> Map.update!(:all, &(&1 + count))
    end)
  end

  @spec page_size() :: pos_integer()
  def page_size, do: @page_size

  @doc "Who did something here, also the ones who left."
  @spec people(Ecto.UUID.t()) :: [User.t()]
  def people(organization_id),
    do: organization_id |> AuditQueries.visible() |> AuditQueries.people() |> Repo.all()

  @doc "Gives the CSV file to `fun`, a part at a time. Times are in UTC."
  @spec export_csv(Ecto.UUID.t(), filters(), acc, (iodata(), acc -> acc)) :: acc
        when acc: term()
  def export_csv(organization_id, filters, acc, fun) do
    header = Csv.line(~w(time person action name detail project ip_address))

    organization_id
    |> AuditQueries.visible()
    |> AuditQueries.filter(filters)
    |> AuditQueries.newest_first()
    |> Csv.export(
      header,
      &(&1 |> Repo.preload([:user, :project]) |> Enum.map(fn log -> csv_line(log) end)),
      acc,
      fun
    )
  end

  defp csv_line(log) do
    Csv.line([
      DateTime.to_iso8601(log.inserted_at),
      person(log),
      words(log.action),
      log.name,
      log.detail,
      log.project && log.project.name,
      log.ip_address
    ])
  end

  @doc "The email of who did it. Without a user, an address says that it was not the server."
  @spec person(AuditLog.t()) :: String.t()
  def person(%{user: %{email: email}}), do: email
  def person(%{ip_address: address}) when is_binary(address), do: "Someone without an account"
  def person(_log), do: "The server"

  defp query(organization_id, filters) do
    organization_id
    |> AuditQueries.visible()
    |> AuditQueries.filter(filters)
    |> AuditQueries.newest_first()
    |> AuditQueries.with_names()
  end

  # ── Delete ───────────────────────────────────────────────────

  @doc "Deletes what is older than each organization keeps."
  @spec prune() :: :ok
  def prune do
    Repo.delete_all(AuditQueries.old(@personal_days), timeout: :infinity)
    :ok
  end
end
