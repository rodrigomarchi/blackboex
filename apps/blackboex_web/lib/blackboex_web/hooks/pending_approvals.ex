defmodule BlackboexWeb.Hooks.PendingApprovals do
  @moduledoc """
  Keeps the number of approvals in the sidebar right while a page of the project is open.

  The message stops here, except in the page of the approvals, which also reloads its list.
  """

  import Phoenix.LiveView

  alias Blackboex.Approvals
  alias BlackboexWeb.ApprovalLive
  alias BlackboexWeb.Components.SidebarTreeComponent

  @spec on_mount(atom(), map(), map(), Phoenix.LiveView.Socket.t()) ::
          {:cont, Phoenix.LiveView.Socket.t()}
  def on_mount(:default, _params, _session, socket) do
    if connected?(socket), do: Approvals.subscribe(socket.assigns.current_scope.project.id)
    {:cont, attach_hook(socket, :pending_approvals, :handle_info, &handle_info/2)}
  end

  defp handle_info(:approvals_changed, socket) do
    SidebarTreeComponent.refresh(socket)

    if socket.view == ApprovalLive.Index, do: {:cont, socket}, else: {:halt, socket}
  end

  defp handle_info(_message, socket), do: {:cont, socket}
end
