defmodule BlackboexWeb.Hooks.SetOrganization do
  @moduledoc """
  LiveView on_mount hook that sets the current organization on the scope.

  Loads from session `organization_id`. Falls back to user's first org
  if the org doesn't exist, user lost membership, or no org_id is set.
  """

  import Phoenix.Component, only: [update: 3]

  alias Blackboex.Organizations

  @spec on_mount(atom(), map(), map(), Phoenix.LiveView.Socket.t()) ::
          {:cont, Phoenix.LiveView.Socket.t()} | {:halt, Phoenix.LiveView.Socket.t()}
  def on_mount(:default, _params, session, socket) do
    {:cont,
     update(socket, :current_scope, &Organizations.put_in_scope(&1, session["organization_id"]))}
  end
end
