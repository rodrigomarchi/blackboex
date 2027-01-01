defmodule BlackboexWeb.Components.FlowEditor.NodePalette do
  @moduledoc """
  Icon-only sidebar with the types of steps. Each one is dragged to the canvas, or chosen with a
  click, a tap or the keyboard, which puts it in the middle.
  """

  use BlackboexWeb, :html

  attr :node_types, :list, required: true

  @spec node_palette(map()) :: Phoenix.LiveView.Rendered.t()
  def node_palette(assigns) do
    ~H"""
    <aside
      class="flex w-14 shrink-0 flex-col items-center border-r bg-card py-2 gap-1 overflow-y-auto"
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
        class="flex size-9 cursor-grab items-center justify-center rounded-lg border border-transparent hover:border-primary/50 hover:shadow-sm active:cursor-grabbing transition-all"
        style={"color: #{node.color}"}
      >
        <.icon name={node.icon} class="size-5" />
      </div>
    </aside>
    """
  end
end
