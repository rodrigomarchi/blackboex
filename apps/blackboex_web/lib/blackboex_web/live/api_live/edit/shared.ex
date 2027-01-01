defmodule BlackboexWeb.ApiLive.Edit.Shared do
  @moduledoc """
  What all the tabs of the API editor share: each one calls `load_api/2` in its mount.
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
           test_summary: Helpers.derive_test_summary(api.validation_report)
         )}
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
      :test_summary
    ])
  end

  # ── Helpers ──────────────────────────────────────────────────────────

  @spec edit_tab_path(Phoenix.LiveView.Socket.t(), String.t()) :: String.t()
  def edit_tab_path(%{assigns: %{current_scope: scope, api: api}}, tab),
    do: Helpers.edit_tab_path(scope, api, tab)

  @doc "Copies the URL of the API to the clipboard."
  @spec copy_url(Phoenix.LiveView.Socket.t()) :: {:noreply, Phoenix.LiveView.Socket.t()}
  def copy_url(%{assigns: %{org: org, project: project, api: api}} = socket),
    do: {:noreply, push_event(socket, "copy_to_clipboard", %{text: api_path(org, project, api)})}
end
