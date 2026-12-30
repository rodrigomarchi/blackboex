defmodule BlackboexWeb.Hooks.SetPreferredProject do
  @moduledoc """
  LiveView on_mount hook of the pages that are not inside a project, such as the organization
  and the settings of the user.

  Fills the scope with what the address does not say, from the last visit of the user, so the
  sidebar continues to show the project where they were.
  """

  import Phoenix.Component, only: [assign: 3]

  alias Blackboex.Accounts.Scope
  alias Blackboex.Organizations
  alias Blackboex.Projects
  alias Blackboex.TwoSteps
  alias BlackboexWeb.LastVisited

  @spec on_mount(atom(), map(), map(), Phoenix.LiveView.Socket.t()) ::
          {:cont, Phoenix.LiveView.Socket.t()}
  def on_mount(:default, _params, _session, %{assigns: %{current_scope: scope}} = socket),
    do: {:cont, assign(socket, :current_scope, fill(scope))}

  defp fill(%Scope{user: user, organization: nil} = scope) do
    case LastVisited.resolve(user) do
      {:ok, organization, project} -> put_allowed(scope, [organization, project])
      {:org_only, organization} -> put_allowed(scope, [organization])
      :none -> scope
    end
  end

  defp fill(%Scope{user: user, organization: organization, project: nil} = scope) do
    case LastVisited.resolve_project_for_org(user, organization) do
      {:ok, project} -> put(scope, project)
      :none -> scope
    end
  end

  defp fill(scope), do: scope

  # Nothing of an organization is in the sidebar of who still has to turn on the two steps
  defp put_allowed(scope, [organization | _] = places) do
    if TwoSteps.allowed?(organization, scope.user),
      do: Enum.reduce(places, scope, &put(&2, &1)),
      else: scope
  end

  defp put(scope, %Organizations.Organization{} = organization) do
    membership = Organizations.get_user_membership(organization, scope.user)
    Scope.with_organization(scope, organization, membership)
  end

  defp put(scope, %Projects.Project{} = project) do
    {:ok, scope} = Projects.enter(scope, project)
    scope
  end
end
