defmodule Blackboex.Projects do
  @moduledoc """
  The Projects context. Manages projects and project memberships within organizations.
  """

  import Ecto.Query, warn: false

  alias Blackboex.Accounts.Scope
  alias Blackboex.Accounts.User
  alias Blackboex.Apis
  alias Blackboex.Audit
  alias Blackboex.Organizations
  alias Blackboex.Organizations.Membership
  alias Blackboex.Projects.{Project, ProjectMembership, ProjectQueries}
  alias Blackboex.Repo
  alias Blackboex.TwoSteps

  @spec create_project(
          Blackboex.Organizations.Organization.t(),
          Blackboex.Accounts.User.t(),
          map()
        ) ::
          {:ok, %{project: Project.t(), membership: ProjectMembership.t()}}
          | {:error, Ecto.Changeset.t()}
  def create_project(organization, user, attrs) do
    attrs = Map.put(attrs, :organization_id, organization.id)

    Repo.transact(fn ->
      with {:ok, project} <- Repo.insert(Project.changeset(%Project{}, attrs)),
           {:ok, membership} <- insert_admin_membership(project, user) do
        Audit.record(project, "project.created")
        {:ok, %{project: project, membership: membership}}
      end
    end)
  end

  defp insert_admin_membership(project, user) do
    %ProjectMembership{}
    |> ProjectMembership.changeset(%{project_id: project.id, user_id: user.id, role: :admin})
    |> Repo.insert()
  end

  @doc "The projects that a member of the organization can enter, by name."
  @spec list_user_projects(Ecto.UUID.t(), integer()) :: [Project.t()]
  def list_user_projects(organization_id, user_id),
    do: organization_id |> ProjectQueries.for_user(user_id) |> Repo.all()

  @doc "`list_user_projects/2` with the counts of what each one has."
  @spec list_user_projects_with_counts(Ecto.UUID.t(), integer()) :: [map()]
  def list_user_projects_with_counts(organization_id, user_id) do
    organization_id
    |> ProjectQueries.for_user(user_id)
    |> ProjectQueries.with_counts()
    |> Repo.all()
  end

  @doc """
  What each project has: how many things of each area, the approvals that wait, and the runs that
  failed in the last day. An area without anything is not in the map.
  """
  @spec contents([Project.t()]) :: %{Ecto.UUID.t() => %{atom() => pos_integer()}}
  def contents(projects) do
    projects
    |> Enum.map(& &1.id)
    |> ProjectQueries.content(DateTime.add(DateTime.utc_now(), -1, :day))
    |> Repo.all()
    |> Enum.group_by(&elem(&1, 0), fn {_id, area, count} ->
      {String.to_existing_atom(area), count}
    end)
    |> Map.new(fn {id, counts} -> {id, Map.new(counts)} end)
  end

  @doc "The scope of a person inside each project, when they can enter: `enter/2` for a list."
  @spec enter_all(Scope.t(), [Project.t()]) :: %{Ecto.UUID.t() => Scope.t()}
  def enter_all(%Scope{} = scope, projects) do
    memberships =
      scope.user.id
      |> ProjectQueries.memberships(Enum.map(projects, & &1.id))
      |> Repo.all()
      |> Map.new(&{&1.project_id, &1})

    Map.new(projects, &{&1.id, Scope.with_project(scope, &1, memberships[&1.id])})
  end

  @doc "Whether a person can enter a project, also by the rule of login of its organization."
  @spec can_enter?(User.t(), Project.t()) :: boolean()
  def can_enter?(%User{} = user, %Project{} = project) do
    project.organization_id
    |> ProjectQueries.for_user(user.id)
    |> where([p], p.id == ^project.id)
    |> Repo.exists?()
    |> Kernel.and(
      project.organization_id
      |> Organizations.get_organization()
      |> TwoSteps.allowed?(user)
    )
  end

  @doc """
  The scope of a person inside a project of their organization, with the role that they have
  there. What a person can do is always decided with the scope of the project that owns the
  thing, and not with the one of the screen that is open.
  """
  @spec enter(Scope.t(), Project.t() | Ecto.UUID.t() | nil) ::
          {:ok, Scope.t()} | {:error, :forbidden}
  def enter(
        %Scope{organization: %{id: org_id}, membership: %Membership{role: role}} = scope,
        %Project{organization_id: org_id} = project
      ) do
    # The owners and the admins of the organization enter without a membership of the project
    if role in [:owner, :admin],
      do: {:ok, Scope.with_project(scope, project, nil)},
      else: enter_as_member(scope, project)
  end

  def enter(%Scope{organization: %{id: org_id}} = scope, project_id) when is_binary(project_id) do
    with {:ok, id} <- Ecto.UUID.cast(project_id),
         %Project{} = project <- get_project(org_id, id) do
      enter(scope, project)
    else
      _invalid_or_missing -> {:error, :forbidden}
    end
  end

  def enter(_scope, _project), do: {:error, :forbidden}

  @doc """
  The same scope with the roles that the person has now. A screen can be open for hours, and a
  role that changed applies to what the person does next.
  """
  @spec refresh(Scope.t()) :: Scope.t()
  def refresh(%Scope{organization: nil} = scope), do: scope

  def refresh(%Scope{organization: org, user: user, project: project} = scope) do
    scope = %{scope | membership: Organizations.get_user_membership(org, user)}

    case enter(scope, project) do
      {:ok, scope} -> scope
      {:error, :forbidden} -> %{scope | project_membership: nil}
    end
  end

  defp enter_as_member(scope, project) do
    case get_project_membership(project, scope.user) do
      nil -> {:error, :forbidden}
      membership -> {:ok, Scope.with_project(scope, project, membership)}
    end
  end

  @spec get_default_project(Ecto.UUID.t()) :: Project.t() | nil
  def get_default_project(organization_id) do
    from(p in Project,
      where: p.organization_id == ^organization_id,
      order_by: [asc: p.inserted_at, asc: p.id],
      limit: 1
    )
    |> Repo.one()
  end

  @spec get_project(Ecto.UUID.t(), Ecto.UUID.t()) :: Project.t() | nil
  def get_project(organization_id, project_id) do
    organization_id
    |> ProjectQueries.by_org_and_id(project_id)
    |> Repo.one()
  end

  @doc """
  Checks that a project belongs to an organization. Missing ids pass: the changeset is what
  requires them.
  """
  @spec ensure_in_org(Ecto.UUID.t() | nil, Ecto.UUID.t() | nil) :: :ok | {:error, :forbidden}
  def ensure_in_org(project_id, organization_id)
      when is_nil(project_id) or is_nil(organization_id),
      do: :ok

  def ensure_in_org(project_id, organization_id) do
    case get_project(organization_id, project_id) do
      %Project{} -> :ok
      nil -> {:error, :forbidden}
    end
  end

  @spec get_project_by_slug(Ecto.UUID.t(), String.t()) :: Project.t() | nil
  def get_project_by_slug(organization_id, slug) do
    organization_id
    |> ProjectQueries.by_org_and_slug(slug)
    |> Repo.one()
  end

  @spec update_project(Project.t(), map()) :: {:ok, Project.t()} | {:error, Ecto.Changeset.t()}
  def update_project(%Project{} = project, attrs) do
    changeset = Project.update_changeset(project, attrs)
    result = Repo.update(changeset)

    if changeset.changes == %{},
      do: result,
      else: Audit.record(result, "project.updated", detail: changed(changeset))
  end

  @names %{
    history_days: "for how long the history stays",
    ai_limit_micros: "limit of AI spending"
  }

  defp changed(%{changes: changes}),
    do: Enum.map_join(changes, " and ", fn {field, _value} -> @names[field] || "#{field}" end)

  @spec delete_project(Project.t()) :: {:ok, Project.t()} | {:error, Ecto.Changeset.t()}
  def delete_project(%Project{} = project) do
    for api <- Apis.list_for_project(project.id), do: Apis.forget_code(api)
    project |> Repo.delete() |> Audit.record("project.deleted")
  end

  @spec add_project_member(Project.t(), Blackboex.Accounts.User.t(), atom()) ::
          {:ok, ProjectMembership.t()} | {:error, Ecto.Changeset.t()}
  def add_project_member(%Project{} = project, user, role) do
    %ProjectMembership{}
    |> ProjectMembership.changeset(%{
      project_id: project.id,
      user_id: user.id,
      role: role
    })
    |> Repo.insert()
    |> Audit.record("project_member.added", detail: "#{role}")
  end

  @spec remove_project_member(ProjectMembership.t()) ::
          {:ok, ProjectMembership.t()} | {:error, Ecto.Changeset.t()}
  def remove_project_member(%ProjectMembership{} = membership) do
    membership |> Repo.delete() |> Audit.record("project_member.removed")
  end

  @spec update_project_member_role(ProjectMembership.t(), atom()) ::
          {:ok, ProjectMembership.t()} | {:error, Ecto.Changeset.t()}
  def update_project_member_role(%ProjectMembership{} = membership, role) do
    membership
    |> ProjectMembership.changeset(%{role: role})
    |> Repo.update()
    |> Audit.record("project_member.role_changed", detail: "#{membership.role} → #{role}")
  end

  @spec get_project_membership(Project.t(), Blackboex.Accounts.User.t()) ::
          ProjectMembership.t() | nil
  def get_project_membership(%Project{} = project, user) do
    Repo.get_by(ProjectMembership, project_id: project.id, user_id: user.id)
  end

  @spec list_eligible_members(
          Blackboex.Organizations.Organization.t(),
          Project.t()
        ) :: [Membership.t()]
  def list_eligible_members(%{id: org_id}, %Project{id: project_id}) do
    from(m in Membership,
      where: m.organization_id == ^org_id,
      where:
        m.user_id not in subquery(
          from(pm in ProjectMembership,
            where: pm.project_id == ^project_id,
            select: pm.user_id
          )
        ),
      order_by: [asc: m.inserted_at, asc: m.id],
      preload: [:user]
    )
    |> Repo.all()
  end

  @spec list_project_members(Ecto.UUID.t()) :: [ProjectMembership.t()]
  def list_project_members(project_id) do
    from(pm in ProjectMembership,
      where: pm.project_id == ^project_id,
      order_by: [asc: pm.inserted_at, asc: pm.id],
      preload: [:user]
    )
    |> Repo.all()
  end
end
