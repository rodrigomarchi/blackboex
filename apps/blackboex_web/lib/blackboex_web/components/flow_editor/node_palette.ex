defmodule BlackboexWeb.Components.FlowEditor.NodePalette do
  @moduledoc """
  Sidebar with the types of steps, with their names when the window has room. Each one is dragged to
  the canvas, or chosen with a click, a tap or the keyboard, which puts it after the selected step.
  """

  use BlackboexWeb, :html

  attr :node_types, :list, required: true

  @spec node_palette(map()) :: Phoenix.LiveView.Rendered.t()
  def node_palette(assigns) do
    ~H"""
    <aside
      class="flex w-14 shrink-0 flex-col items-center gap-1 overflow-y-auto border-r bg-card py-2 xl:w-44 xl:items-stretch xl:px-2"
      data-testid="flow-node-palette"
    >
      <div
        :for={node <- @node_types}
        draggable="true"
        role="button"
        tabindex="0"
        aria-label={"Add #{node.label}"}
        data-palette-node
        data-testid={"flow-palette-node-#{node.type}"}
        data-node-type={node.type}
        data-node-label={node.label}
        data-node-inputs={node.inputs}
        data-node-outputs={node.outputs}
        title={node.label}
        class="flex size-9 shrink-0 cursor-grab items-center justify-center gap-2.5 rounded-lg border border-transparent transition-all hover:border-primary/50 hover:shadow-sm active:cursor-grabbing xl:w-full xl:justify-start xl:px-2"
        style={"color: #{node.color}"}
      >
        <.icon name={node.icon} class="size-5 shrink-0" />
        <span class="hidden truncate text-sm text-foreground xl:inline">{node.label}</span>
      </div>
    </aside>
    """
  end
end
