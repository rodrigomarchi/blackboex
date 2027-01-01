defmodule BlackboexWeb.Showcase.Sections.Drawer do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.Drawer
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <div class="flex h-72 justify-end">
    <.drawer title="History" icon="hero-clock" on_close="close" on_expand="expand">
      <p class="text-sm">Anything goes here.</p>
    </.drawer>
  </div>
  """

  @code_1 ~S"""
  <div class="flex h-48 justify-end">
    <.drawer title="Execution" on_close="close" on_back="back">
      <:note><span class="font-mono text-xs text-muted-foreground">a1b2c3</span></:note>
      <p class="text-sm">Details of one item.</p>
    </.drawer>
  </div>
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0, code_1: @code_1)

    ~H"""
    <.section_header
      title="Drawer"
      description="Panel that opens beside the canvas of an editor, with a header and a body that scrolls."
      module="BlackboexWeb.Components.Shared.Drawer"
    />
    <div class="space-y-10">
      <.showcase_block title="With an icon" code={@code_0}>
        <div class="flex h-72 justify-end contain-layout">
          <.drawer title="History" icon="hero-clock" on_close="close" on_expand="expand">
            <p class="text-sm">Anything goes here.</p>
          </.drawer>
        </div>
      </.showcase_block>

      <.showcase_block title="With a way back" code={@code_1}>
        <div class="flex h-48 justify-end contain-layout">
          <.drawer title="Execution" on_close="close" on_back="back">
            <:note><span class="font-mono text-xs text-muted-foreground">a1b2c3</span></:note>
            <p class="text-sm">Details of one item.</p>
          </.drawer>
        </div>
      </.showcase_block>
    </div>
    """
  end
end
