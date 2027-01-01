defmodule Blackboex.Tables.TableQueries do
  @moduledoc """
  Queries of tables and rows.

  Values are compared as JSON, so a value of another type is never an error: it does not match.
  """

  import Ecto.Query

  alias Blackboex.FlowExecutions.Json
  alias Blackboex.SearchPattern
  alias Blackboex.Tables.DataTable
  alias Blackboex.Tables.Row
  alias Blackboex.Tenancy

  @type filter :: {column :: String.t(), operator :: String.t(), value :: term()}

  @spec for_project(Ecto.UUID.t()) :: Ecto.Query.t()
  def for_project(project_id),
    do: DataTable |> Tenancy.scope_project(project_id) |> order_by([t], asc: t.name)

  @spec by_id(Ecto.Queryable.t(), Ecto.UUID.t()) :: Ecto.Query.t()
  def by_id(query, id), do: where(query, [t], t.id == ^id)

  @spec by_slug(Ecto.Queryable.t(), String.t()) :: Ecto.Query.t()
  def by_slug(query, slug), do: where(query, [t], t.slug == ^slug)

  @spec row_counts(Ecto.UUID.t()) :: Ecto.Query.t()
  def row_counts(project_id) do
    from r in Row,
      join: t in DataTable,
      on: t.id == r.table_id,
      where: t.project_id == ^project_id,
      group_by: r.table_id,
      select: {r.table_id, count()}
  end

  @doc "The newest rows of each table, for a preview."
  @spec newest_rows([Ecto.UUID.t()], pos_integer()) :: Ecto.Query.t()
  def newest_rows(table_ids, count) do
    rows =
      from r in Row,
        where: r.table_id == parent_as(:table).id,
        order_by: [desc: r.inserted_at, desc: r.id],
        limit: ^count

    from t in DataTable,
      as: :table,
      where: t.id in ^table_ids,
      inner_lateral_join: r in subquery(rows),
      on: true,
      order_by: [desc: r.inserted_at, desc: r.id],
      select: r
  end

  @spec rows(Ecto.UUID.t()) :: Ecto.Query.t()
  def rows(table_id), do: from(r in Row, where: r.table_id == ^table_id)

  @spec filter(Ecto.Query.t(), [filter()]) :: Ecto.Query.t()
  def filter(query, filters), do: Enum.reduce(filters, query, &where_value(&2, &1))

  @doc "Rows where some value has the text."
  @spec search(Ecto.Query.t(), String.t() | nil) :: Ecto.Query.t()
  def search(query, text) when text in [nil, ""], do: query

  def search(query, text) do
    where(
      query,
      [r],
      fragment(
        "EXISTS (SELECT 1 FROM jsonb_each_text(?) AS v WHERE v.value ILIKE ?)",
        r.data,
        ^SearchPattern.contains(text)
      )
    )
  end

  @doc "Sorts by a column, or by the time of the row. The id decides between equal values."
  @spec sort(Ecto.Query.t(), {:asc | :desc, String.t()}) :: Ecto.Query.t()
  def sort(query, {:asc, name}) when name in ~w(inserted_at updated_at),
    do: order_by(query, [r], [{:asc, field(r, ^time(name))}, {:asc, r.id}])

  def sort(query, {:desc, name}) when name in ~w(inserted_at updated_at),
    do: order_by(query, [r], [{:desc, field(r, ^time(name))}, {:desc, r.id}])

  def sort(query, {:asc, name}) do
    order_by(query, [r],
      asc_nulls_last: fragment("?->(?::text)", r.data, ^name),
      asc: r.id
    )
  end

  def sort(query, {:desc, name}) do
    order_by(query, [r],
      desc_nulls_last: fragment("?->(?::text)", r.data, ^name),
      desc: r.id
    )
  end

  @doc "Rows with the same value in a column, except one."
  @spec duplicates(Ecto.UUID.t(), String.t(), term(), Ecto.UUID.t()) :: Ecto.Query.t()
  def duplicates(table_id, name, value, except_id) do
    from r in filter(rows(table_id), [{name, "eq", value}]), where: r.id != ^except_id
  end

  @doc "How many values of a column are in more than one row."
  @spec repeated(Ecto.UUID.t(), String.t()) :: Ecto.Query.t()
  def repeated(table_id, name) do
    from r in rows(table_id),
      where: fragment("jsonb_exists(?, ?)", r.data, ^name),
      select: %{
        count: count() - fragment("count(DISTINCT ?->(?::text))", r.data, ^name)
      }
  end

  # ── Private ──────────────────────────────────────────────────

  defp time("inserted_at"), do: :inserted_at
  defp time("updated_at"), do: :updated_at

  defp where_value(query, {"id", "eq", value}) do
    case Ecto.UUID.cast(value) do
      {:ok, id} -> where(query, [r], r.id == ^id)
      :error -> where(query, false)
    end
  end

  defp where_value(query, {name, "empty", _value}),
    do: where(query, [r], not fragment("jsonb_exists(?, ?)", r.data, ^name))

  defp where_value(query, {name, "not_empty", _value}),
    do: where(query, [r], fragment("jsonb_exists(?, ?)", r.data, ^name))

  # The index answers this one
  defp where_value(query, {name, "eq", value}),
    do: where(query, [r], fragment("? @> ?", r.data, type(^%{name => value}, :map)))

  # An empty value is also different
  defp where_value(query, {name, "neq", value}),
    do: where(query, [r], not fragment("? @> ?", r.data, type(^%{name => value}, :map)))

  defp where_value(query, {name, "contains", value}) do
    where(
      query,
      [r],
      fragment("?->>(?::text) ILIKE ?", r.data, ^name, ^SearchPattern.contains(to_string(value)))
    )
  end

  defp where_value(query, {name, "gt", value}),
    do: where(query, [r], fragment("?->(?::text) > ?", r.data, ^name, type(^value, Json)))

  defp where_value(query, {name, "gte", value}),
    do: where(query, [r], fragment("?->(?::text) >= ?", r.data, ^name, type(^value, Json)))

  defp where_value(query, {name, "lt", value}),
    do: where(query, [r], fragment("?->(?::text) < ?", r.data, ^name, type(^value, Json)))

  defp where_value(query, {name, "lte", value}),
    do: where(query, [r], fragment("?->(?::text) <= ?", r.data, ^name, type(^value, Json)))
end
