defmodule BlackboexWeb.Components.FlowEditor.PropertiesDrawer do
  @moduledoc """
  Properties drawer panel for the flow editor.
  Renders the side panel that appears when a node is selected.
  """

  use BlackboexWeb, :html

  import BlackboexWeb.Components.FlowEditor.NodeProperties
  import BlackboexWeb.Components.FlowEditor.StepEntries
  import BlackboexWeb.Components.Shared.CodeEditorField
  import BlackboexWeb.Components.Shared.Drawer

  alias BlackboexWeb.FlowLive.Debug

  attr :node, :map, default: nil
  attr :tab, :string, default: "settings"
  attr :expanded, :boolean, default: false
  attr :state_variables, :list, default: []
  attr :org_flows, :list, default: []
  attr :sub_flow_schema, :list, default: []
  attr :tools, :list, default: []
  attr :tables, :list, default: []
  attr :tables_path, :string, default: nil
  attr :collections, :list, default: []
  attr :knowledge_path, :string, default: nil
  attr :integrations_url, :string, default: nil

  @spec properties_drawer(map()) :: Phoenix.LiveView.Rendered.t()
  def properties_drawer(%{node: nil} = assigns) do
    ~H"""
    """
  end

  def properties_drawer(%{node: %{type: "exec_data"}} = assigns) do
    json =
      case assigns.node.data do
        %{"output" => output} when not is_nil(output) ->
          Jason.encode!(output, pretty: true)

        _ ->
          "{}"
      end

    assigns = assign(assigns, json: json)

    ~H"""
    <.drawer
      title="Execution Data"
      icon="hero-document-text"
      icon_class="bg-accent-violet/10 text-accent-violet"
      on_close="close_drawer"
      data-testid="flow-properties-drawer"
      data-node-id={@node.id}
      data-node-type={@node.type}
    >
      <.code_editor_field
        id={"exec-data-viewer-#{@node.id}"}
        value={@json}
        max_height="max-h-[80vh]"
        class="w-full rounded-lg"
      />
    </.drawer>
    """
  end

  def properties_drawer(assigns) do
    ~H"""
    <.drawer
      title={@node.label}
      icon={@node.icon}
      icon_class={nil}
      icon_style={"background: #{@node.color}15; color: #{@node.color}"}
      on_expand="toggle_drawer_expand"
      expanded={@expanded}
      on_close="close_drawer"
      data-testid="flow-properties-drawer"
      data-node-id={@node.id}
      data-node-type={@node.type}
    >
      <.step_entries entries={@node.entries} />
      <.node_properties
        type={@node.type}
        data={@node.data}
        node_id={@node.id}
        tab={@tab}
        state_variables={@state_variables}
        org_flows={@org_flows}
        sub_flow_schema={@sub_flow_schema}
        tools={@tools}
        tables={@tables}
        tables_path={@tables_path}
        collections={@collections}
        knowledge_path={@knowledge_path}
        integrations_url={@integrations_url}
      />
      <div :if={Debug.testable?(@node.type)} class="border-t pt-4">
        <.button
          variant="outline"
          size="sm"
          class="w-full"
          phx-click="open_step_test"
          data-testid="flow-open-step-test"
        >
          <.icon name="hero-beaker" class="mr-1.5 size-4 text-accent-teal" /> Test this step
        </.button>
      </div>
    </.drawer>
    """
  end
end
