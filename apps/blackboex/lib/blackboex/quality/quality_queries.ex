defmodule Blackboex.Quality.QualityQueries do
  @moduledoc "Queries of the cases of quality and of their runs. No side effects."

  import Ecto.Query

  alias Blackboex.Quality.Result
  alias Blackboex.Quality.Run
  alias Blackboex.Quality.TestCase

  @spec cases(Ecto.UUID.t()) :: Ecto.Query.t()
  def cases(flow_id),
    do: from(c in TestCase, where: c.flow_id == ^flow_id, order_by: [c.inserted_at, c.id])

  @spec runs(Ecto.UUID.t()) :: Ecto.Query.t()
  def runs(flow_id),
    do: from(r in Run, where: r.flow_id == ^flow_id, order_by: [desc: r.inserted_at])

  @spec running(Ecto.Query.t()) :: Ecto.Query.t()
  def running(query), do: where(query, [r], r.status == :running)

  @doc "The run that ended before another one."
  @spec before(Run.t()) :: Ecto.Query.t()
  def before(%Run{} = run) do
    from r in runs(run.flow_id),
      where: r.inserted_at < ^run.inserted_at and r.status == :completed,
      limit: 1
  end

  @spec with_results(Ecto.Query.t()) :: Ecto.Query.t()
  def with_results(query) do
    results =
      from r in Result,
        join: c in assoc(r, :case),
        order_by: [c.inserted_at, c.id],
        preload: [case: c]

    preload(query, results: ^results)
  end

  @doc "What the results of a run add up to: `{waiting, passed, cost}`."
  @spec totals(Ecto.UUID.t()) :: Ecto.Query.t()
  def totals(run_id) do
    from r in Result,
      where: r.run_id == ^run_id,
      select: {
        filter(count(), r.status == :waiting),
        filter(count(), r.status == :passed),
        type(coalesce(sum(r.cost_micros), 0), :integer)
      }
  end

  @spec locked_run(Ecto.UUID.t()) :: Ecto.Query.t()
  def locked_run(id), do: from(r in Run, where: r.id == ^id, lock: "FOR UPDATE")
end
