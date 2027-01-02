defmodule BlackboexWeb.Components.FlowEditor.FlowHeader do
  @moduledoc "The `<.thing_header>` of the flow editor: if the flow is active, and all that its editor does."

  use BlackboexWeb, :html

  import BlackboexWeb.Components.DropdownMenu
  import BlackboexWeb.Components.Editor.SaveIndicator
  import BlackboexWeb.Components.Shared.ThingHeader
  import BlackboexWeb.Components.UI.StatusDot

  attr :flow, :map, required: true
  attr :scope, :map, required: true
  attr :path, :string, required: true, doc: "the address of the flow, without `/edit`"
  attr :save_status, :atom, default: nil, values: [nil, :saving, :saved, :unsaved]
  attr :chat_open, :boolean, default: false

  @spec flow_header(map()) :: Phoenix.LiveView.Rendered.t()
  def flow_header(assigns) do
    assigns =
      assign(assigns,
        active?: assigns.flow.status == "active",
        unsaved?: assigns.save_status == :unsaved
      )

    ~H"""
    <.thing_header kind={:flows} thing={@flow} scope={@scope}>
      <:badge>
        <.status_dot status={@flow.status} label={if @active?, do: "Active", else: "Draft"} />
        <.save_indicator :if={@save_status} status={@save_status} />
      </:badge>
      <:actions>
        <.header_action
          icon="hero-sparkles"
          label="Agent"
          color="text-accent-violet"
          on={@chat_open}
          phx-click="toggle_chat"
          data-testid="flow-action-agent"
        />
        <.header_action
          icon="hero-calendar-days"
          label="Automation"
          color="text-accent-cyan"
          phx-click="open_automation_drawer"
          data-testid="flow-action-automation"
        />
        <.header_action
          icon="hero-clock"
          label="History"
          color="text-accent-sky"
          phx-click="open_executions_drawer"
          data-testid="flow-action-history"
        />
        <.header_action
          icon="hero-square-3-stack-3d"
          label="Versions"
          color="text-accent-amber"
          phx-click="open_versions"
          data-testid="flow-action-versions"
        />
        <.header_action
          icon="hero-check-badge"
          label="Quality"
          color="text-accent-violet"
          navigate={"#{@path}/quality"}
          data-testid="flow-action-quality"
        />
        <.dropdown_menu class="z-20">
          <.dropdown_menu_trigger
            as_tag="button"
            type="button"
            title="More"
            aria-label="More"
            class="flex size-8 items-center justify-center rounded-md text-muted-foreground hover:bg-accent hover:text-foreground"
            data-testid="flow-more"
          >
            <.icon name="hero-ellipsis-horizontal" class="size-4" />
          </.dropdown_menu_trigger>
          <.dropdown_menu_content align="end" class="w-48 rounded-lg border bg-popover p-1 shadow-lg">
            <.menu_item
              icon="hero-document-duplicate-mini"
              navigate={"#{@path}/copy"}
              data-testid="flow-action-copy"
            >
              Copy
            </.menu_item>
            <.menu_item
              icon="hero-code-bracket-mini"
              phx-click="request_json_preview"
              data-testid="flow-action-json"
            >
              See as JSON
            </.menu_item>
            <.menu_item
              :if={@active?}
              icon="hero-pause-circle-mini"
              phx-click="deactivate_flow"
              data-testid="flow-action-pause"
            >
              Pause
            </.menu_item>
            <.menu_item
              icon="hero-book-open-mini"
              href={guide_path(@scope, "/flows")}
              data-testid="guide-link"
            >
              Guide
            </.menu_item>
          </.dropdown_menu_content>
        </.dropdown_menu>

        <span class="h-5 w-px bg-border max-sm:hidden" />

        <%!-- The labels never change: the buttons would move under the mouse of who leaves a field --%>
        <.button
          variant="outline"
          size="sm"
          phx-click="request_save"
          disabled={@save_status == :saving}
          data-testid="flow-action-save"
        >
          Save
        </.button>
        <.button
          variant={if @active?, do: "primary", else: "outline"}
          size="sm"
          phx-click="open_run_drawer"
          title={@unsaved? && "Saves the flow, then runs it"}
          data-testid="flow-action-run"
        >
          <.icon name="hero-play-mini" class="size-4" /> Run
        </.button>
        <.button
          :if={!@active?}
          variant="primary"
          size="sm"
          phx-click="activate_flow"
          title={@unsaved? && "Saves the flow, then activates it"}
          data-testid="flow-action-activate"
        >
          <.icon name="hero-bolt-mini" class="size-4" /> Activate
        </.button>
      </:actions>
    </.thing_header>
    """
  end
end
