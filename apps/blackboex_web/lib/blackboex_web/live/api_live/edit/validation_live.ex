defmodule BlackboexWeb.ApiLive.Edit.ValidationLive do
  @moduledoc false

  use BlackboexWeb, :live_view

  import BlackboexWeb.ApiLive.Edit.EditorShell
  import BlackboexWeb.Components.Editor.ValidationDashboard

  alias BlackboexWeb.ApiLive.Edit.Shared

  @impl true
  def mount(params, _session, socket) do
    case Shared.load_api(socket, params) do
      {:ok, socket} ->
        {:ok, assign(socket, pipeline_status: nil)}

      {:error, socket} ->
        {:ok, socket}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.editor_shell {Shared.shell_assigns(assigns)} active_tab="validation">
      <.editor_tab_panel padding="sm" spacing="none">
        <.validation_dashboard
          report={@validation_report}
          loading={@pipeline_status != nil && @pipeline_status != :done}
        />
      </.editor_tab_panel>
    </.editor_shell>
    """
  end

  # ── Private Helpers ───────────────────────────────────────────────────
end
