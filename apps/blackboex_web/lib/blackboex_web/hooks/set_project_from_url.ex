defmodule BlackboexWeb.Hooks.SetProjectFromUrl do
  @moduledoc """
  LiveView on_mount hook that sets the current project from the
  `:project_slug` URL param.

  Requires `SetOrganizationFromUrl` (or equivalent) to have run first so
  that `current_scope` already carries the organization and membership.

  - Redirects to login when the project slug is invalid.
  - Redirects to login when the user cannot enter the project (`Blackboex.Projects.enter/2`).
  """

  import Phoenix.Component, only: [assign: 3]

  alias Blackboex.Accounts.Scope
  alias Blackboex.Projects

  @spec on_mount(atom(), map(), map(), Phoenix.LiveView.Socket.t()) ::
          {:cont, Phoenix.LiveView.Socket.t()} | {:halt, Phoenix.LiveView.Socket.t()}
  def on_mount(:default, %{"project_slug" => slug}, _session, socket) do
    case socket.assigns.current_scope do
      %Scope{organization: %{id: org_id}} = scope ->
        enter(socket, scope, Projects.get_project_by_slug(org_id, slug))

      _no_organization ->
        {:cont, socket}
    end
  end

  def on_mount(:default, _params, _session, socket), do: {:cont, socket}

  defp enter(socket, scope, project) do
    case Projects.enter(scope, project) do
      {:ok, scope} -> {:cont, assign(socket, :current_scope, scope)}
      {:error, :forbidden} -> {:halt, Phoenix.LiveView.redirect(socket, to: "/users/log-in")}
    end
  end
end
