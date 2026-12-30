defmodule Blackboex.History do
  @moduledoc """
  What happened in a project: executions of flows, calls of APIs, requests of the Run tab and runs
  of the AI agents. Each project says for how many days it keeps them (`Project.history_days`), and
  `Blackboex.Workers.HistoryWorker` deletes the older ones each hour.

  What still runs, or waits for a person or an event, is never deleted. The time counts from the
  end. The numbers of `llm_usage` and `api_metric_rollups` stay.
  """

  import Ecto.Query, only: [limit: 2, select: 3, where: 3]

  alias Blackboex.History.HistoryQueries
  alias Blackboex.Projects.Project
  alias Blackboex.Repo

  @batch 500

  @type usage :: %{HistoryQueries.kind() => non_neg_integer()}

  @doc "Deletes what is older than each project keeps, a few at a time."
  @spec prune(pos_integer()) :: :ok
  def prune(batch \\ @batch) do
    projects = where(Project, [p], not is_nil(p.history_days))

    for {project_id, days} <- Repo.all(select(projects, [p], {p.id, p.history_days})),
        kind <- HistoryQueries.kinds() do
      kind |> HistoryQueries.older(project_id, cutoff(days)) |> delete(kind, batch)
    end

    :ok
  end

  @doc "How many of each kind the project has."
  @spec usage(Ecto.UUID.t()) :: usage()
  def usage(project_id) do
    Map.new(HistoryQueries.kinds(), fn kind ->
      {kind, kind |> HistoryQueries.of_project(project_id) |> Repo.aggregate(:count)}
    end)
  end

  @doc "How many a project loses when it keeps only the last `days`."
  @spec count_older(Ecto.UUID.t(), pos_integer() | nil) :: non_neg_integer()
  def count_older(_project_id, nil), do: 0

  def count_older(project_id, days) do
    HistoryQueries.kinds()
    |> Enum.map(&(&1 |> HistoryQueries.older(project_id, cutoff(days)) |> Repo.aggregate(:count)))
    |> Enum.sum()
  end

  defp cutoff(days), do: DateTime.add(DateTime.utc_now(), -days, :day)

  defp delete(query, kind, batch) do
    ids = query |> select([r], r.id) |> limit(^batch)
    {count, _rows} = kind |> HistoryQueries.by_ids(ids) |> Repo.delete_all()
    if count == batch, do: delete(query, kind, batch), else: :ok
  end
end
