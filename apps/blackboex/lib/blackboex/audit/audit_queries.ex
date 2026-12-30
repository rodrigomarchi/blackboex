defmodule Blackboex.Audit.AuditQueries do
  @moduledoc "Queries of the activity of an organization."

  import Ecto.Query

  alias Blackboex.Accounts.User
  alias Blackboex.Audit.{Actions, AuditLog}
  alias Blackboex.Organizations.{Membership, Organization}

  @doc """
  What happened in the organization, and what its people did with their login since they joined:
  that has no organization.
  """
  @spec visible(Ecto.UUID.t()) :: Ecto.Query.t()
  def visible(organization_id) do
    members =
      from m in Membership,
        where:
          m.organization_id == ^organization_id and m.user_id == parent_as(:log).user_id and
            m.inserted_at <= parent_as(:log).inserted_at,
        select: 1

    from l in AuditLog,
      as: :log,
      where:
        l.organization_id == ^organization_id or
          (is_nil(l.organization_id) and exists(subquery(members)))
  end

  @spec filter(Ecto.Queryable.t(), map()) :: Ecto.Query.t()
  def filter(query, filters), do: Enum.reduce(filters, query, &filter_by/2)

  defp filter_by({_any, nil}, query), do: query

  defp filter_by({:user_id, :server}, query),
    do: where(query, [l], is_nil(l.user_id) and is_nil(l.ip_address))

  defp filter_by({:user_id, id}, query), do: where(query, [l], l.user_id == ^id)
  defp filter_by({:group, group}, query), do: where(query, [l], l.action in ^Actions.of(group))
  defp filter_by({:days, days}, query), do: where(query, [l], l.inserted_at > ago(^days, "day"))

  @spec newest_first(Ecto.Queryable.t()) :: Ecto.Query.t()
  def newest_first(query), do: order_by(query, [l], desc: l.inserted_at, desc: l.id)

  @doc "With who did it and the project, which can be gone."
  @spec with_names(Ecto.Queryable.t()) :: Ecto.Query.t()
  def with_names(query) do
    from l in query,
      left_join: u in assoc(l, :user),
      left_join: p in assoc(l, :project),
      preload: [user: u, project: p]
  end

  @spec count_by_action(Ecto.Queryable.t()) :: Ecto.Query.t()
  def count_by_action(query),
    do: from(l in query, group_by: l.action, select: {l.action, count()})

  @doc "The people of these entries, by email."
  @spec people(Ecto.Queryable.t()) :: Ecto.Query.t()
  def people(query) do
    ids = from l in query, distinct: true, select: l.user_id
    from u in User, where: u.id in subquery(ids), order_by: u.email
  end

  @doc "What is older than its organization keeps. What has none stays for `days`."
  @spec old(pos_integer()) :: Ecto.Query.t()
  def old(days) do
    expired =
      from o in Organization,
        where:
          o.id == parent_as(:log).organization_id and
            parent_as(:log).inserted_at < ago(o.activity_days, "day"),
        select: 1

    from l in AuditLog,
      as: :log,
      where:
        (is_nil(l.organization_id) and l.inserted_at < ago(^days, "day")) or
          exists(subquery(expired))
  end
end
