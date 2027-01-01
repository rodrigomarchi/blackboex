defmodule BlackboexWeb.Hooks.ConfirmDialog do
  @moduledoc """
  Asks before an action runs. Handles the events of `<.confirm_dialog>` for the LiveView:

      on_mount {BlackboexWeb.Hooks.ConfirmDialog, MyLive.Helpers}

  The module has `build_confirm/2`, which describes the dialog of an action in `@confirm`, or
  returns `nil`. The confirm button sends the `:event` of the dialog with its `:meta`, like any
  other button. This hook closes the dialog and the LiveView handles the event. When another hook
  handles it, this one comes first.
  """

  import Phoenix.Component, only: [assign: 2]
  import Phoenix.LiveView, only: [attach_hook: 4]

  @type confirm :: %{
          required(:title) => String.t(),
          required(:description) => String.t(),
          required(:event) => String.t(),
          required(:meta) => map(),
          optional(:variant) => atom(),
          optional(:confirm_label) => String.t()
        }

  @callback build_confirm(action :: String.t() | nil, params :: map()) :: confirm() | nil

  @spec on_mount(module(), map(), map(), Phoenix.LiveView.Socket.t()) ::
          {:cont, Phoenix.LiveView.Socket.t()}
  def on_mount(module, _params, _session, socket) do
    socket =
      socket
      |> assign(confirm: nil)
      |> attach_hook(:confirm_dialog, :handle_event, &handle_event(module, &1, &2, &3))

    {:cont, socket}
  end

  defp handle_event(module, "request_confirm", params, socket),
    do: {:halt, assign(socket, confirm: module.build_confirm(params["action"], params))}

  defp handle_event(_module, "dismiss_confirm", _params, socket),
    do: {:halt, assign(socket, confirm: nil)}

  defp handle_event(_module, event, _params, %{assigns: %{confirm: %{event: event}}} = socket),
    do: {:cont, assign(socket, confirm: nil)}

  defp handle_event(_module, _event, _params, socket), do: {:cont, socket}
end
