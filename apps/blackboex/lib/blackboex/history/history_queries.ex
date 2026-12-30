defmodule Blackboex.History.HistoryQueries do
  @moduledoc "Queries of what happened in a project, by kind. No side effects."

  import Ecto.Query

  alias Blackboex.AgentConversations.AgentRun
  alias Blackboex.Apis.Api
  alias Blackboex.Apis.InvocationLog
  alias Blackboex.ArtifactProposals.ArtifactProposal
  alias Blackboex.FlowExecutions.FlowExecution
  alias Blackboex.Plans.Plan
  alias Blackboex.Quality.Run
  alias Blackboex.Testing.TestRequest

  @schemas %{
    flow_executions: FlowExecution,
    invocation_logs: InvocationLog,
    test_requests: TestRequest,
    agent_runs: AgentRun,
    quality_runs: Run
  }

  @type kind ::
          :flow_executions | :invocation_logs | :test_requests | :agent_runs | :quality_runs

  @spec kinds() :: [kind()]
  def kinds, do: Map.keys(@schemas)

  @spec of_project(kind(), Ecto.UUID.t()) :: Ecto.Query.t()
  def of_project(:test_requests, project_id) do
    from r in TestRequest,
      join: a in Api,
      on: a.id == r.api_id,
      where: a.project_id == ^project_id
  end

  def of_project(kind, project_id),
    do: from(r in Map.fetch!(@schemas, kind), where: r.project_id == ^project_id)

  @doc "The ones that ended before a time and that nothing needs any more."
  @spec older(kind(), Ecto.UUID.t(), DateTime.t()) :: Ecto.Query.t()
  def older(kind, project_id, cutoff) do
    kind
    |> of_project(project_id)
    |> where([r], r.inserted_at < ^cutoff)
    |> ended(kind, cutoff)
  end

  @spec by_ids(kind(), Ecto.Query.t()) :: Ecto.Query.t()
  def by_ids(kind, ids),
    do: from(r in Map.fetch!(@schemas, kind), where: r.id in subquery(ids))

  # The database deletes a sub-flow together with the execution that started it
  defp ended(query, :flow_executions, cutoff) do
    active =
      from c in FlowExecution,
        where: c.parent_execution_id == parent_as(:execution).id,
        where: c.status in ["pending", "running", "halted"]

    from e in query,
      as: :execution,
      where: e.status in ["completed", "failed"] and is_nil(e.parent_execution_id),
      where: coalesce(e.finished_at, e.inserted_at) < ^cutoff,
      where: not exists(active)
  end

  defp ended(query, :agent_runs, cutoff) do
    to_review =
      from p in ArtifactProposal, where: p.run_id == parent_as(:run).id and p.status == "pending"

    plans =
      from p in Plan,
        where: p.run_id == parent_as(:run).id and p.status in ["draft", "approved", "running"]

    from r in query,
      as: :run,
      where: r.status not in [:pending, :running],
      where: coalesce(r.completed_at, r.inserted_at) < ^cutoff,
      where: not exists(to_review) and not exists(plans)
  end

  defp ended(query, :quality_runs, _cutoff), do: where(query, [r], r.status == :completed)
  defp ended(query, _kind, _cutoff), do: query
end
