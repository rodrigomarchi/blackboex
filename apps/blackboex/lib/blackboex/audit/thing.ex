defmodule Blackboex.Audit.Thing do
  @moduledoc "What an entry of the activity says about a thing: where it is and its name."

  alias Blackboex.Accounts.User
  alias Blackboex.Apis.ApiKey
  alias Blackboex.Files.StoredFile
  alias Blackboex.FlowSchedules.FlowSchedule
  alias Blackboex.Interfaces.Interface
  alias Blackboex.Organizations.{Membership, Organization}
  alias Blackboex.Projects.{Project, ProjectMembership}
  alias Blackboex.Repo

  @spec describe(struct()) :: map()
  def describe(%User{id: id}), do: %{thing_id: to_string(id)}

  def describe(%Organization{id: id, name: name}),
    do: %{thing_id: id, organization_id: id, name: name}

  def describe(%Project{id: id} = project),
    do: %{
      thing_id: id,
      organization_id: project.organization_id,
      project_id: id,
      name: project.name
    }

  def describe(%Membership{} = membership),
    do: put(membership, membership, Repo.preload(membership, :user).user.email)

  def describe(%ProjectMembership{} = membership) do
    membership = Repo.preload(membership, [:user, :project])
    put(membership, in_project(membership.project), membership.user.email)
  end

  def describe(%ApiKey{} = key), do: put(key, key, key.label || key.key_prefix)

  def describe(%StoredFile{} = file),
    do: put(file, in_project(Repo.preload(file, :project).project), file.name)

  def describe(%Interface{} = interface),
    do: put(interface, Repo.preload(interface, :flow).flow, interface.title)

  def describe(%FlowSchedule{} = schedule) do
    flow = Repo.preload(schedule, :flow).flow
    put(schedule, flow, flow.name)
  end

  def describe(thing), do: put(thing, thing, name(thing))

  defp put(thing, place, name) do
    %{
      thing_id: thing.id,
      organization_id: place.organization_id,
      project_id: Map.get(place, :project_id),
      name: name
    }
  end

  defp in_project(project),
    do: %{organization_id: project.organization_id, project_id: project.id}

  defp name(%{name: name}), do: name
  defp name(%{title: title}), do: title
  defp name(%{email: email}), do: email
end
