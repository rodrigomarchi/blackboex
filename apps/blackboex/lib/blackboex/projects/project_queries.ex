defmodule Blackboex.Projects.ProjectQueries do
  @moduledoc """
  Query builders for Projects. Only contains query builders -- no Repo calls.
  """
  import Ecto.Query, warn: false

  alias Blackboex.Apis.Api
  alias Blackboex.Approvals.ApprovalQueries
  alias Blackboex.Flows.Flow
  alias Blackboex.Organizations.Membership
  alias Blackboex.Pages.Page
  alias Blackboex.Playgrounds.Playground
  alias Blackboex.Projects.{Project, ProjectMembership}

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
