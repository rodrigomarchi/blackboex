defmodule BlackboexWeb.Hooks.SpendingWarnings do
  @moduledoc """
  LiveView on_mount hook that finds the limits of AI spending of the project that are close or
  reached. The layouts show them. The editor of a flow also adds the ones of the flow.

  It costs nothing for a project without a limit. The page of the spending has its own numbers.
  """

  import Phoenix.Component, only: [assign: 3]

  alias Blackboex.LLM

  @spec on_mount(atom(), map(), map(), Phoenix.LiveView.Socket.t()) ::
          {:cont, Phoenix.LiveView.Socket.t()}
  def on_mount(:default, _params, _session, socket) do
    project = socket.assigns.current_scope.project
    {:cont, assign(socket, :spending_warnings, LLM.spending_warnings(project))}
  end
end
