defmodule Blackboex.LLM.Spending do
  @moduledoc """
  What a project spends with AI in a month, and the limits that stop it.

  A project can have a monthly limit, and so can each of its flows. `check/1` runs before each call
  to a model. The call that passes the limit ends, because nobody knows its cost before, and the
  next one does not start. A month begins on its first day, in UTC.
  """

  alias Blackboex.Flows.Flow
  alias Blackboex.LLM.Cost
  alias Blackboex.LLM.SpendingLimitError
  alias Blackboex.LLM.SpendingQueries
  alias Blackboex.Projects.Project
  alias Blackboex.Repo

  # From this part of the limit on, the screens warn
  @near 80

  @typedoc "How much of a limit is gone. `level` is what the screens show."
  @type status :: %{
          scope: :project | :flow,
          spent: Cost.t(),
          limit: Cost.t(),
          percent: non_neg_integer(),
          level: :ok | :near | :reached
        }

  @type totals :: %{
          calls: non_neg_integer(),
          tokens: non_neg_integer(),
          cost: Cost.t(),
          unpriced: non_neg_integer(),
          cut: non_neg_integer()
        }

  @typedoc "A month of one project or more. The lists have the most expensive first."
  @type report :: %{
          month: Date.t(),
          total: totals(),
          forecast: Cost.t() | nil,
          days: [map()],
          projects: [map()],
          flows: [map()],
          interfaces: [map()],
          operations: [map()],
          models: [map()]
        }

  # ── Limits ───────────────────────────────────────────────────

  @doc "Whether a call can start. The limits are the ones of now, also for a flow that already runs."
  @spec check(%{
          required(:project_id) => Ecto.UUID.t(),
          required(:flow_id) => Ecto.UUID.t() | nil,
          optional(atom()) => term()
        }) :: :ok | {:error, SpendingLimitError.t()}
  def check(%{project_id: project_id, flow_id: flow_id}) do
    with :ok <- check(:project, project_id), do: check(:flow, flow_id)
  end

  defp check(_scope, nil), do: :ok

  defp check(scope, id) do
    case scope |> SpendingQueries.limit(id) |> Repo.one() |> status(scope, id) do
      %{level: :reached, limit: limit} ->
        {:error, SpendingLimitError.exception(scope: scope, limit: limit)}

      _can_spend ->
        :ok
    end
  end

  @doc "How much of its limit a project or a flow spent in this month. `nil` without a limit."
  @spec status(Project.t() | Flow.t()) :: status() | nil
  def status(%Project{} = project), do: status(project.ai_limit_micros, :project, project.id)
  def status(%Flow{} = flow), do: status(flow.ai_limit_micros, :flow, flow.id)

  defp status(nil, _scope, _id), do: nil
  defp status(limit, scope, id), do: status_of(scope, spent(scope, id), limit)

  @doc "The limits that are close or already reached: of the project, and of a flow if there is one."
  @spec warnings(Project.t(), Flow.t() | nil) :: [status()]
  def warnings(project, flow \\ nil) do
    for owner <- [project, flow],
        owner != nil,
        %{level: level} = status <- [status(owner)],
        level != :ok,
        do: status
  end

  defp spent(scope, id) do
    calls = SpendingQueries.in_month(Date.utc_today())

    query =
      if scope == :project,
        do: SpendingQueries.of_projects(calls, [id]),
        else: SpendingQueries.of_flow(calls, id)

    Repo.one(SpendingQueries.totals(query)).cost
  end

  defp status_of(_scope, _spent, nil), do: nil

  defp status_of(scope, spent, limit) do
    percent = div(spent * 100, limit)

    level =
      cond do
        spent >= limit -> :reached
        percent >= @near -> :near
        true -> :ok
      end

    %{scope: scope, spent: spent, limit: limit, percent: percent, level: level}
  end

  # ── Report ───────────────────────────────────────────────────

  @doc "What some projects spent in a month, and where. `month` is any day of it."
  @spec report([Ecto.UUID.t()], Date.t()) :: report()
  def report(project_ids, month) do
    month = Date.beginning_of_month(month)
    calls = month |> SpendingQueries.in_month() |> SpendingQueries.of_projects(project_ids)
    total = calls |> SpendingQueries.totals() |> Repo.one()

    %{
      month: month,
      total: total,
      forecast: forecast(total.cost, month, Date.utc_today()),
      days: days(calls, month),
      projects: projects(calls, project_ids),
      flows: flows(calls, project_ids),
      interfaces: interfaces(calls),
      operations: list(SpendingQueries.by_operation(calls)),
      models: list(SpendingQueries.by_model(calls))
    }
  end

  # The first days say too little about a month
  defp forecast(cost, month, today) do
    if cost > 0 and Date.beginning_of_month(today) == month and today.day >= 3,
      do: div(cost * Date.days_in_month(month), today.day)
  end

  defp days(calls, month) do
    found = calls |> SpendingQueries.by_day() |> Repo.all() |> Map.new(&{&1.day, &1})

    for day <- Date.range(month, Date.end_of_month(month)),
        do: Map.get(found, day, Map.put(nothing(), :day, day))
  end

  defp projects(calls, project_ids) do
    spent = by_key(SpendingQueries.by_project(calls))
    project_ids |> SpendingQueries.projects() |> Repo.all() |> join(spent, :project)
  end

  defp flows(calls, project_ids) do
    spent = by_key(SpendingQueries.by_flow(calls))
    project_ids |> SpendingQueries.flows(Map.keys(spent)) |> Repo.all() |> join(spent, :flow)
  end

  defp interfaces(calls) do
    spent = by_key(SpendingQueries.by_interface(calls))
    found = spent |> Map.keys() |> SpendingQueries.interfaces() |> Repo.all()
    most_expensive(for interface <- found, do: Map.merge(interface, spent[interface.id]))
  end

  defp join(owners, spent, scope) do
    most_expensive(
      for owner <- owners do
        totals = Map.get(spent, owner.id, nothing())
        status = status_of(scope, totals.cost, owner.ai_limit_micros)
        owner |> Map.merge(totals) |> Map.put(:status, status)
      end
    )
  end

  defp list(query), do: query |> Repo.all() |> most_expensive()

  defp by_key(query), do: query |> Repo.all() |> Map.new(&Map.pop!(&1, :key))

  defp most_expensive(rows),
    do: Enum.sort_by(rows, &{-&1.cost, -&1.calls, to_string(&1[:name] || &1[:key])})

  defp nothing, do: %{calls: 0, tokens: 0, cost: 0, unpriced: 0, cut: 0}
end
