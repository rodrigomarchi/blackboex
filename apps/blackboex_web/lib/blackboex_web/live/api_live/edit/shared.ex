defmodule BlackboexWeb.ApiLive.Edit.Shared do
  @moduledoc """
  Shared mount logic and command palette handling for all Edit LiveViews.
  Each tab LiveView calls `load_api/2` in its mount and delegates
  command palette events to this module.
  """

  import Phoenix.Component
  import Phoenix.LiveView
  import BlackboexWeb.Components.Helpers, only: [api_path: 3, project_path: 2]

  alias Blackboex.Apis
  alias BlackboexWeb.ApiLive.Edit.Helpers

  @spec load_api(Phoenix.LiveView.Socket.t(), map()) ::
          {:ok, Phoenix.LiveView.Socket.t()} | {:error, Phoenix.LiveView.Socket.t()}
  def load_api(socket, params) do
    %{organization: org, project: project} = scope = socket.assigns.current_scope

    case Apis.get_api_by_slug(project.id, params["api_slug"]) do
      nil ->
        {:error,
         socket
         |> put_flash(:error, "API not found")
         |> push_navigate(to: project_path(scope, "/apis"))}

      api ->
        {:ok,
         assign(socket,
           api: api,
           org: org,
           project: project,
           page_title: "Edit: #{api.name}",
           versions: Apis.list_versions(api.id),
           selected_version: nil,
           generation_status: api.generation_status,
           validation_report: Helpers.restore_validation_report(api.validation_report),
           test_summary: Helpers.derive_test_summary(api.validation_report),
           command_palette_open: false,
           command_palette_query: "",
           command_palette_selected: 0
         )}
    end
  end

  # ── Command Palette Events ──────────────────────────────────────────

  import BlackboexWeb.Components.Editor.CommandPalette, only: [filter_commands: 2]

  @spec handle_command_palette(String.t(), map(), Phoenix.LiveView.Socket.t()) ::
          {:noreply, Phoenix.LiveView.Socket.t()}
  def handle_command_palette("toggle_command_palette", _params, socket) do
    {:noreply,
     assign(socket,
       command_palette_open: !socket.assigns.command_palette_open,
       command_palette_query: "",
       command_palette_selected: 0
     )}
  end

  def handle_command_palette("close_panels", _params, socket) do
    if socket.assigns.command_palette_open do
      {:noreply, assign(socket, command_palette_open: false, command_palette_query: "")}
    else
      {:noreply, socket}
    end
  end

  def handle_command_palette("command_palette_search", %{"command_query" => query}, socket) do
    {:noreply, assign(socket, command_palette_query: query, command_palette_selected: 0)}
  end

  def handle_command_palette("command_palette_navigate", %{"direction" => "up"}, socket) do
    idx = max(socket.assigns.command_palette_selected - 1, 0)
    {:noreply, assign(socket, command_palette_selected: idx)}
  end

  def handle_command_palette("command_palette_navigate", %{"direction" => "down"}, socket) do
    commands = filter_commands(socket.assigns.command_palette_query, socket.assigns.api)
    idx = min(socket.assigns.command_palette_selected + 1, length(commands) - 1)
    {:noreply, assign(socket, command_palette_selected: idx)}
  end

  def handle_command_palette("command_palette_exec", %{"event" => event_name}, socket) do
    socket = assign(socket, command_palette_open: false, command_palette_query: "")
    {:noreply, push_navigate(socket, to: command_to_path(socket, event_name))}
  end

  def handle_command_palette("command_palette_exec_first", _params, socket) do
    commands = filter_commands(socket.assigns.command_palette_query, socket.assigns.api)

    case Enum.at(commands, socket.assigns.command_palette_selected) do
      nil ->
        {:noreply, socket}

      cmd ->
        socket =
          assign(socket,
            command_palette_open: false,
            command_palette_query: "",
            command_palette_selected: 0
          )

        {:noreply, push_navigate(socket, to: command_to_path(socket, cmd.event))}
    end
  end

  @doc "What the shell of the editor needs, from the assigns of a tab."
  @spec shell_assigns(map()) :: map()
  def shell_assigns(assigns) do
    Map.take(assigns, [
      :current_scope,
      :api,
      :versions,
      :selected_version,
      :generation_status,
      :validation_report,
      :test_summary,
      :command_palette_open,
      :command_palette_query,
      :command_palette_selected
    ])
  end

  # ── Helpers ──────────────────────────────────────────────────────────

  @spec edit_tab_path(Phoenix.LiveView.Socket.t(), String.t()) :: String.t()
  def edit_tab_path(%{assigns: %{current_scope: scope, api: api}}, tab),
    do: Helpers.edit_tab_path(scope, api, tab)

  defp command_to_path(socket, "toggle_chat"), do: edit_tab_path(socket, "chat")
  defp command_to_path(socket, "toggle_config"), do: edit_tab_path(socket, "publish")
  defp command_to_path(socket, "toggle_bottom_panel"), do: edit_tab_path(socket, "run")
  defp command_to_path(socket, "switch_tab_" <> tab), do: edit_tab_path(socket, tab)
  defp command_to_path(socket, _), do: edit_tab_path(socket, "chat")

  @doc "Copies the URL of the API to the clipboard."
  @spec copy_url(Phoenix.LiveView.Socket.t()) :: {:noreply, Phoenix.LiveView.Socket.t()}
  def copy_url(%{assigns: %{org: org, project: project, api: api}} = socket),
    do: {:noreply, push_event(socket, "copy_to_clipboard", %{text: api_path(org, project, api)})}
end
