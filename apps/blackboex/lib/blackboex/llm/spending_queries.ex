defmodule Blackboex.LLM.SpendingQueries do
  @moduledoc "Query builders for `llm_usage`: what AI calls cost, by month and by what asked for them."

  import Ecto.Query

  alias Blackboex.Flows.Flow
  alias Blackboex.Interfaces.Interface
  alias Blackboex.LLM.Usage
  alias Blackboex.Projects.Project

  # These steps of a flow ask a model
  @ai_steps ~w(ai knowledge)

  # Failures that can come after the provider did the work, and did not say what it costs
  @can_cost ~w(timeout answer_incomplete interrupted call_failed)

  @type month :: Date.t()

  @doc "The calls of a month. The month is any day of it, in UTC."
  @spec in_month(Ecto.Queryable.t(), month()) :: Ecto.Query.t()
  def in_month(queryable \\ Usage, month) do
    first = month |> Date.beginning_of_month() |> DateTime.new!(~T[00:00:00.000000])
    next = month |> Date.end_of_month() |> Date.add(1) |> DateTime.new!(~T[00:00:00.000000])
    where(queryable, [u], u.inserted_at >= ^first and u.inserted_at < ^next)
  end

  @spec of_projects(Ecto.Queryable.t(), [Ecto.UUID.t()]) :: Ecto.Query.t()
  def of_projects(queryable, project_ids), do: where(queryable, [u], u.project_id in ^project_ids)

  @spec of_flow(Ecto.Queryable.t(), Ecto.UUID.t()) :: Ecto.Query.t()
  def of_flow(queryable, flow_id), do: where(queryable, [u], u.flow_id == ^flow_id)

  @doc "What a group of calls did and cost."
  @spec totals(Ecto.Queryable.t()) :: Ecto.Query.t()
  def totals(queryable) do
    select(queryable, [u], %{
      calls: count(u.id),
      tokens: type(coalesce(sum(u.input_tokens + u.output_tokens), 0), :integer),
      cost: type(coalesce(sum(u.cost_micros), 0), :integer),
      unpriced:
        filter(
          count(u.id),
          u.cost_micros == 0 and u.input_tokens + u.output_tokens > 0
        ),
      cut: filter(count(u.id), u.cost_micros == 0 and u.error in ^@can_cost)
    })
  end

  @spec by_day(Ecto.Queryable.t()) :: Ecto.Query.t()
  def by_day(queryable) do
    queryable
    |> group_by([u], fragment("?::date", u.inserted_at))
    |> totals()
    |> select_merge([u], %{day: fragment("?::date", u.inserted_at)})
  end

  @spec by_project(Ecto.Queryable.t()) :: Ecto.Query.t()
  def by_project(queryable), do: by(queryable, :project_id)

  @spec by_flow(Ecto.Queryable.t()) :: Ecto.Query.t()
  def by_flow(queryable), do: queryable |> where([u], not is_nil(u.flow_id)) |> by(:flow_id)

  @spec by_interface(Ecto.Queryable.t()) :: Ecto.Query.t()
  def by_interface(queryable),
    do: queryable |> where([u], not is_nil(u.interface_id)) |> by(:interface_id)

  @spec by_model(Ecto.Queryable.t()) :: Ecto.Query.t()
  def by_model(queryable), do: by(queryable, :model)

  @doc "What did not come from the run of a flow that still exists."
  @spec by_operation(Ecto.Queryable.t()) :: Ecto.Query.t()
  def by_operation(queryable),
    do: queryable |> where([u], is_nil(u.flow_id)) |> by(:operation)

  defp by(queryable, field) do
    queryable
    |> group_by([u], field(u, ^field))
    |> totals()
    |> select_merge([u], %{key: field(u, ^field)})
  end

  @doc "The flows that can spend: with a step that asks a model, or with a limit."
  @spec flows([Ecto.UUID.t()], [Ecto.UUID.t()]) :: Ecto.Query.t()
  def flows(project_ids, spent_ids) do
    kinds = Enum.map(@ai_steps, &%{"type" => &1})
    [ai, knowledge] = Enum.map(kinds, &%{"nodes" => [&1]})

    from f in Flow,
      where: f.project_id in ^project_ids,
      where:
        f.id in ^spent_ids or not is_nil(f.ai_limit_micros) or
          fragment("? @> ?", f.definition, ^ai) or fragment("? @> ?", f.definition, ^knowledge),
      select: map(f, [:id, :name, :project_id, :ai_limit_micros])
  end

  @spec interfaces([Ecto.UUID.t()]) :: Ecto.Query.t()
  def interfaces(ids) do
    from i in Interface,
      join: f in assoc(i, :flow),
      where: i.id in ^ids,
      select: %{id: i.id, name: i.title, kind: i.kind, project_id: f.project_id}
  end

  @spec projects([Ecto.UUID.t()]) :: Ecto.Query.t()
  def projects(ids) do
    from p in Project, where: p.id in ^ids, select: map(p, [:id, :name, :slug, :ai_limit_micros])
  end

  @doc "Reads a limit as it is now, and not as the caller has it."
  @spec limit(:project | :flow, Ecto.UUID.t()) :: Ecto.Query.t()
  def limit(:project, id), do: from(p in Project, where: p.id == ^id, select: p.ai_limit_micros)
  def limit(:flow, id), do: from(f in Flow, where: f.id == ^id, select: f.ai_limit_micros)
end
