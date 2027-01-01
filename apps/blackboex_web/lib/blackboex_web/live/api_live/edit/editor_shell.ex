defmodule BlackboexWeb.ApiLive.Edit.EditorShell do
  @moduledoc """
  Shared shell component for all Edit tab LiveViews.
  Renders header + tab bar + content slot + status bar.
  """

  use BlackboexWeb, :html

  import BlackboexWeb.Components.Apis.ApiStatus
  import BlackboexWeb.Components.Badge
  import BlackboexWeb.Components.Editor.StatusBar
  import BlackboexWeb.Components.Shared.ThingHeader

  alias BlackboexWeb.ApiLive.Edit.Helpers

  attr :api, :map, required: true
  attr :active_tab, :string, required: true
  attr :versions, :list, default: []
  attr :selected_version, :map, default: nil
  attr :generation_status, :string, default: nil
  attr :validation_report, :map, default: nil
  attr :current_scope, :map, required: true
  slot :inner_block, required: true

  @tabs [
    %{id: "chat", label: "Code"},
    %{id: "validation", label: "Validation"},
    %{id: "run", label: "Run"},
    %{id: "metrics", label: "Metrics"},
    %{id: "publish", label: "Publish"},
    %{id: "info", label: "Info"}
  ]

  @spec editor_shell(map()) :: Phoenix.LiveView.Rendered.t()
  def editor_shell(assigns) do
    assigns = assign(assigns, :tabs, @tabs)

    ~H"""
    <div
      class="flex flex-col h-full"
      id="editor-root"
      phx-hook="KeyboardShortcuts"
      data-save={@active_tab == "chat" && "save_code"}
      data-send={@active_tab == "run" && "send_request"}
    >
      <.thing_header kind={:apis} thing={@api} scope={@current_scope}>
        <:badge>
          <.api_status api={@api} generation={@generation_status} />
          <.badge :if={@selected_version} size="xs" variant="info">
            v{@selected_version.version_number}
          </.badge>
        </:badge>
      </.thing_header>

      <div class="flex flex-1 min-h-0">
        <div class="flex flex-col flex-1 min-w-0">
          <%!-- Tab Bar --%>
          <div class="flex items-center overflow-x-auto border-b px-2 shrink-0 bg-card">
            <.link
              :for={tab <- @tabs}
              navigate={Helpers.edit_tab_path(@current_scope, @api, tab.id)}
              class={[
                "flex shrink-0 items-center gap-1.5 px-3 py-1.5 text-xs font-medium border-b-2 transition-colors",
                if(tab.id == @active_tab,
                  do: "border-primary text-primary",
                  else: "border-transparent text-muted-foreground hover:text-foreground"
                )
              ]}
            >
              <.icon name={tab_icon(tab.id)} class={"size-3.5 #{tab_icon_color(tab.id)}"} />
              {tab.label}
              <.badge
                :if={tab.id == "validation" && @validation_report}
                size="xs"
                variant="status"
                class={
                  "ml-1 " <>
                    if(@validation_report.overall == :pass,
                      do: "bg-success/10 text-success-foreground",
                      else: "bg-destructive/10 text-destructive"
                    )
                }
              >
                {if @validation_report.overall == :pass, do: "✓", else: "!"}
              </.badge>
            </.link>
          </div>

          <%!-- Content Area --%>
          <div class="flex-1 min-h-0 relative overflow-hidden">
            {render_slot(@inner_block)}
          </div>
        </div>
      </div>

      <.status_bar versions={@versions} selected_version={@selected_version} />
    </div>
    """
  end

  defp tab_icon("chat"), do: "hero-code-bracket"
  defp tab_icon("validation"), do: "hero-shield-check"
  defp tab_icon("run"), do: "hero-play"
  defp tab_icon("metrics"), do: "hero-chart-bar"
  defp tab_icon("publish"), do: "hero-rocket-launch"
  defp tab_icon("info"), do: "hero-information-circle"
  defp tab_icon(_), do: "hero-squares-2x2"

  defp tab_icon_color("chat"), do: "text-accent-violet"
  defp tab_icon_color("validation"), do: "text-accent-teal"
  defp tab_icon_color("run"), do: "text-accent-emerald"
  defp tab_icon_color("metrics"), do: "text-accent-sky"
  defp tab_icon_color("publish"), do: "text-accent-emerald"
  defp tab_icon_color("info"), do: "text-accent-blue"
  defp tab_icon_color(_), do: "text-muted-foreground"
end
