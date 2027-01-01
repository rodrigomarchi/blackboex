defmodule BlackboexWeb.Hooks.PendingApprovals do
  @moduledoc """
  Keeps `@pending_approvals`, the number in the menu, right while a page of the project is open.

  The message stops here, except in the pages that show the approvals, which also read them again.
  """

  import Phoenix.Component, only: [assign: 2]
  import Phoenix.LiveView

  alias Blackboex.Approvals
  alias BlackboexWeb.ApprovalLive
  alias BlackboexWeb.ProjectLive

  @listeners [ApprovalLive.Index, ProjectLive.Overview]

  @spec on_mount(atom(), map(), map(), Phoenix.LiveView.Socket.t()) ::
          {:cont, Phoenix.LiveView.Socket.t()}
  def on_mount(:default, _params, _session, socket) do
    if connected?(socket), do: Approvals.subscribe(socket.assigns.current_scope.project.id)
    {:cont, socket |> count() |> attach_hook(:pending_approvals, :handle_info, &handle_info/2)}
  end

  defp handle_info(:approvals_changed, socket),
    do: {if(socket.view in @listeners, do: :cont, else: :halt), count(socket)}

  defp handle_info(_message, socket), do: {:cont, socket}

  defp count(socket) do
    project = socket.assigns.current_scope.project
    assign(socket, pending_approvals: Approvals.count_pending(project.id))
  end
end
