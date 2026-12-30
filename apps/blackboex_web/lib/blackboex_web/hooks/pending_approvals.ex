defmodule BlackboexWeb.Hooks.PendingApprovals do
  @moduledoc """
  Keeps the number of approvals in the sidebar right while a page of the project is open.

  The message stops here, except in the page of the approvals, which also reloads its list.
  """

  import Phoenix.LiveView

  alias Blackboex.Approvals
  alias BlackboexWeb.ApprovalLive
  alias BlackboexWeb.Components.SidebarTreeComponent

  # The sidebars of `Layouts`. A page has only those of its layout, and the others are ignored
  @sidebars ~w(app-sidebar-desktop-tree app-sidebar-mobile-tree editor-sidebar-tree)

  @spec on_mount(atom(), map(), map(), Phoenix.LiveView.Socket.t()) ::
          {:cont, Phoenix.LiveView.Socket.t()}
  def on_mount(:default, _params, _session, socket) do
    if connected?(socket), do: Approvals.subscribe(socket.assigns.current_scope.project.id)
    {:cont, attach_hook(socket, :pending_approvals, :handle_info, &handle_info/2)}
  end

  defp handle_info(:approvals_changed, socket) do
    for id <- @sidebars do
      send_update(SidebarTreeComponent,
        id: id,
        current_scope: socket.assigns.current_scope,
        current_path: socket.assigns.current_path
      )
    end

    if socket.view == ApprovalLive.Index, do: {:cont, socket}, else: {:halt, socket}
  end

  defp handle_info(_message, socket), do: {:cont, socket}
end
