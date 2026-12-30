defmodule BlackboexWeb.Components.FlowEditor.FlowHeader do
  @moduledoc """
  Top header bar for the flow editor.
  Shows flow name, public webhook URL, and action buttons.
  """

  use BlackboexWeb, :html

  import BlackboexWeb.Components.Badge
  import BlackboexWeb.Components.UI.SectionHeading

  attr :flow, :map, required: true
  attr :back_path, :string, required: true
  attr :saving, :boolean, default: false
  attr :saved, :boolean, default: false
  attr :chat_open, :boolean, default: false
  attr :guide_path, :string, default: nil
  attr :copy_path, :string, required: true
  attr :quality_path, :string, required: true

  @spec flow_header(map()) :: Phoenix.LiveView.Rendered.t()
  def flow_header(assigns) do
    ~H"""
    <header class="flex h-12 shrink-0 items-center justify-between border-b bg-card px-4">
      <div class="flex items-center gap-3">
        <.link navigate={~p"/"} class="text-foreground hover:text-foreground/80">
          <.logo_icon class="size-7" />
        </.link>
        <.link
          navigate={@back_path}
          class="link-muted"
        >
          <.icon name="hero-arrow-left" class="size-5" />
        </.link>
        <.section_heading level="h1" class="text-sm font-semibold truncate max-w-xs">
          {@flow.name}
        </.section_heading>
        <%= if @flow.status == "active" do %>
          <.badge
            variant="status"
            size="xs"
            class="bg-status-completed/15 text-status-completed-foreground"
          >
            <span class="size-1.5 rounded-full bg-status-completed animate-pulse" /> active
          </.badge>
          <.button
            variant="ghost"
            size="pill"
            phx-click="deactivate_flow"
            class="bg-muted/50 text-muted-foreground hover:bg-accent-orange/15 hover:text-accent-orange transition-colors"
            data-testid="flow-action-pause"
          >
            <.icon name="hero-pause-circle-mini" class="size-3.5" /> Pause
          </.button>
        <% else %>
          <.badge variant="status" size="xs" class="bg-muted text-muted-foreground">
            <span class="size-1.5 rounded-full bg-gray-400" /> draft
          </.badge>
          <.button
            variant="ghost"
            size="pill"
            phx-click="activate_flow"
            class="bg-status-completed/15 text-status-completed-foreground hover:bg-status-completed/25 transition-colors"
            data-testid="flow-action-activate"
          >
            <.icon name="hero-bolt-mini" class="size-3.5" /> Activate
          </.button>
        <% end %>
      </div>

      <div class="flex items-center gap-2">
        <div class="hidden md:flex items-center gap-1 rounded border bg-muted/50 px-2 py-1">
          <.icon name="hero-link-mini" class="size-3.5 text-accent-emerald shrink-0" />
          <span
            class="text-2xs text-muted-foreground font-mono truncate max-w-[200px]"
            data-testid="flow-webhook-url"
          >
            /webhooks/flows/{@flow.organization_id}/{@flow.project_id}/{@flow.slug}
          </span>
          <.button
            variant="ghost-muted"
            size="icon-xs"
            phx-click={JS.dispatch("phx:copy_to_clipboard", detail: %{text: webhook_url(@flow)})}
            title="Copy webhook URL"
          >
            <.icon name="hero-clipboard-document" class="size-3.5 text-accent-sky" />
          </.button>
        </div>

        <span :if={@saved} class="text-xs text-success-foreground">Saved</span>

        <.action
          event="toggle_chat"
          label="Agent"
          icon="hero-sparkles"
          icon_class="text-accent-violet"
          on={@chat_open}
        />
        <.action
          event="open_automation_drawer"
          label="Automation"
          icon="hero-calendar-days"
          icon_class="text-accent-cyan"
        />
        <.action
          event="open_executions_drawer"
          label="History"
          icon="hero-clock"
          icon_class="text-accent-sky"
        />
        <.action
          event="open_versions"
          label="Versions"
          icon="hero-square-3-stack-3d"
          icon_class="text-accent-amber"
        />
        <.action
          event="open_run_drawer"
          label="Run"
          icon="hero-play"
          icon_class="text-accent-emerald"
        />
        <.action
          navigate={@quality_path}
          label="Quality"
          icon="hero-check-badge"
          icon_class="text-accent-violet"
        />
        <.action
          navigate={@copy_path}
          label="Copy"
          icon="hero-document-duplicate"
          icon_class="text-accent-sky"
        />
        <.action
          event="request_json_preview"
          label="JSON"
          icon="hero-code-bracket"
          icon_class="text-accent-violet"
        />
        <.button
          :if={@guide_path}
          variant="outline"
          size="sm"
          href={@guide_path}
          title="Guide"
          data-testid="guide-link"
        >
          <.icon name="hero-book-open" class="size-4 text-accent-blue" />
          <span class="sr-only">Guide</span>
        </.button>
        <.button
          variant="primary"
          size="sm"
          phx-click="request_save"
          disabled={@saving}
          data-testid="flow-action-save"
        >
          <%= if @saving do %>
            <.icon name="hero-arrow-path" class="mr-1.5 size-4 animate-spin" /> Saving...
          <% else %>
            <.icon name="hero-arrow-down-tray" class="mr-1.5 size-4 text-accent-emerald" /> Save
          <% end %>
        </.button>
      </div>
    </header>
    """
  end

  attr :event, :string, default: nil
  attr :navigate, :string, default: nil
  attr :label, :string, required: true
  attr :icon, :string, required: true
  attr :icon_class, :string, required: true
  attr :on, :boolean, default: false

  # Only the icon when the window is not wide, so the save button always fits
  defp action(assigns) do
    ~H"""
    <.button
      variant={if @on, do: "primary", else: "outline"}
      size="sm"
      phx-click={@event}
      navigate={@navigate}
      title={@label}
      data-testid={"flow-action-#{String.downcase(@label)}"}
    >
      <.icon name={@icon} class={"size-4 #{@icon_class}"} />
      <span class="max-2xl:sr-only">{@label}</span>
    </.button>
    """
  end
end
