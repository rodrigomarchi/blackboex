defmodule BlackboexWeb.LastVisited do
  @moduledoc """
  Resolves the organization/project a user should land on after authenticating.

  Order of preference:
    1. The user's persisted `last_organization_id` + `last_project_id` (if the
       user still has access to both).
    2. The persisted `last_organization_id` alone with a project
       that the user can open.
    3. The first organization the user belongs to, with a project that the user can open.
    4. The first organization only, when no project is reachable.
    5. `:none` when the user has no organizations (should not happen in
       practice — registration seeds a personal org + sample project).
  """

  alias Blackboex.Accounts.User
  alias Blackboex.Organizations
  alias Blackboex.Organizations.Organization
  alias Blackboex.Projects
  alias Blackboex.Projects.Project

  @type result ::
          {:ok, Organization.t(), Project.t()}
          | {:org_only, Organization.t()}
          | :none

  @spec resolve(User.t()) :: result()
  def resolve(%User{} = user) do
    with {:last_org, %Organization{} = org} <- last_org_for(user),
         true <- has_org_membership?(org, user) do
      resolve_with_org(user, org)
    else
      _ -> fallback_first_org(user)
    end
  end

  defp last_org_for(%User{last_organization_id: nil}), do: {:last_org, nil}

  defp last_org_for(%User{last_organization_id: id}) do
    {:last_org, Organizations.get_organization(id)}
  end

  defp has_org_membership?(%Organization{} = org, %User{} = user) do
    Organizations.get_user_membership(org, user) != nil
  end

  defp resolve_with_org(%User{} = user, %Organization{} = org) do
    case resolve_project_for_org(user, org) do
      {:ok, project} -> {:ok, org, project}
      :none -> {:org_only, org}
    end
  end

  defp fallback_first_org(%User{} = user) do
    case Organizations.list_user_organizations(user) do
      [%Organization{} = org | _] -> resolve_with_org(user, org)
      [] -> :none
    end
  end

  @doc """
  Resolves the project to land the user on inside a specific organization.

  The last project that they opened when they still can enter it, or the oldest one that they
  can enter, or `:none`.
  """
  @spec resolve_project_for_org(User.t(), Organization.t()) ::
          {:ok, Project.t()} | :none
  def resolve_project_for_org(%User{} = user, %Organization{} = org) do
    projects = Projects.list_user_projects(org.id, user.id)
    last = Enum.find(projects, &(&1.id == user.last_project_id))

    case last || projects |> Enum.sort_by(& &1.inserted_at, DateTime) |> List.first() do
      nil -> :none
      project -> {:ok, project}
    end
  end
end
