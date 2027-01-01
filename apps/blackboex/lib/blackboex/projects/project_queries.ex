defmodule Blackboex.Projects.ProjectQueries do
  @moduledoc """
  Query builders for Projects. Only contains query builders -- no Repo calls.
  """
  import Ecto.Query, warn: false

  alias Blackboex.Apis.Api
  alias Blackboex.Approvals.ApprovalQueries
  alias Blackboex.Files.StoredFile
  alias Blackboex.FlowExecutions.FlowExecutionQueries
  alias Blackboex.Flows.Flow
  alias Blackboex.FlowSchedules.FlowSchedule
  alias Blackboex.Interfaces.Interface
  alias Blackboex.Knowledge.Collection
  alias Blackboex.Organizations.Membership
  alias Blackboex.Pages.Page
  alias Blackboex.Playgrounds.Playground
  alias Blackboex.Projects.{Project, ProjectMembership}
  alias Blackboex.Tables.DataTable

  @spec by_org_and_slug(Ecto.UUID.t(), String.t()) :: Ecto.Query.t()
  def by_org_and_slug(org_id, slug) do
    from p in Project,
      where: p.organization_id == ^org_id and p.slug == ^slug
  end

  @spec by_org_and_id(Ecto.UUID.t(), Ecto.UUID.t()) :: Ecto.Query.t()
  def by_org_and_id(org_id, project_id) do
    from p in Project,
      where: p.organization_id == ^org_id and p.id == ^project_id
  end

  @doc """
  The projects of an organization that a member of it can enter: all of them for the owners and
  the admins, and for the others the ones they are a member of.
  """
  @spec for_user(Ecto.UUID.t(), integer()) :: Ecto.Query.t()
  def for_user(org_id, user_id) do
    from p in Project,
      as: :project,
      join: m in Membership,
      on: m.organization_id == p.organization_id and m.user_id == ^user_id,
      where: p.organization_id == ^org_id,
      where:
        m.role in [:owner, :admin] or
          exists(
            from pm in ProjectMembership,
              where: pm.project_id == parent_as(:project).id and pm.user_id == ^user_id
          ),
      order_by: [asc: p.name, asc: p.id]
  end

  # What a project has, each one with its area. A form, a chat and a schedule belong to a flow
  @content [
    flows: Flow,
    apis: Api,
    playgrounds: Playground,
    pages: Page,
    tables: DataTable,
    knowledge: Collection,
    files: StoredFile
  ]

  @doc "How many things of each area the projects have: `{project_id, area, count}`."
  @spec content([Ecto.UUID.t()], DateTime.t()) :: Ecto.Query.t()
  def content(project_ids, failed_since) do
    own = for {area, schema} <- @content, do: {area, from(x in schema, as: :owner)}

    of_flows = [
      forms: of_flow(from i in Interface, where: i.kind == "form"),
      chats: of_flow(from i in Interface, where: i.kind == "chat"),
      schedules: of_flow(FlowSchedule)
    ]

    now = [
      approvals: from(a in ApprovalQueries.pending(), as: :owner),
      failed:
        from(e in FlowExecutionQueries.runs(),
          as: :owner,
          where: e.status == "failed" and e.inserted_at >= ^failed_since
        )
    ]

    (own ++ of_flows ++ now)
    |> Enum.map(fn {area, query} -> count_in(query, Atom.to_string(area), project_ids) end)
    |> Enum.reduce(&union_all(&2, ^&1))
  end

  defp of_flow(query), do: from(x in query, join: f in assoc(x, :flow), as: :owner)

  defp count_in(query, area, project_ids) do
    from [owner: o] in query,
      where: o.project_id in ^project_ids,
      group_by: o.project_id,
      select: {o.project_id, type(^area, :string), count()}
  end

  @spec memberships(integer(), [Ecto.UUID.t()]) :: Ecto.Query.t()
  def memberships(user_id, project_ids) do
    from pm in ProjectMembership,
      where: pm.user_id == ^user_id and pm.project_id in ^project_ids
  end

  @doc """
  Adds the counts of what each project of `for_user/2` has, in the same SQL query.

  Each row is a plain map:
  `%{project: Project.t(), pages_count: integer(), apis_count: integer(),
     flows_count: integer(), playgrounds_count: integer(), approvals_count: integer()}`

  `approvals_count` has only the ones that wait for a decision.
  """
  @spec with_counts(Ecto.Query.t()) :: Ecto.Query.t()
  def with_counts(projects) do
    pages_q = from p in Page, where: p.project_id == parent_as(:project).id, select: count()
    apis_q = from a in Api, where: a.project_id == parent_as(:project).id, select: count()
    flows_q = from f in Flow, where: f.project_id == parent_as(:project).id, select: count()

    playgrounds_q =
      from pg in Playground, where: pg.project_id == parent_as(:project).id, select: count()

    approvals_q =
      from a in ApprovalQueries.pending(),
        where: a.project_id == parent_as(:project).id,
        select: count()

    from p in projects,
      select: %{
        project: p,
        pages_count: subquery(pages_q),
        apis_count: subquery(apis_q),
        flows_count: subquery(flows_q),
        playgrounds_count: subquery(playgrounds_q),
        approvals_count: subquery(approvals_q)
      }
  end
end
