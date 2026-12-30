defmodule BlackboexWeb.Showcase.Sections.ColorSwatches do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.ColorSwatches
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.color_swatches colors={~w(blue violet teal amber)} selected="violet" event="choose" />
  <div class={scope_class("violet")}><.button variant="primary">Its color</.button></div>
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0)

    ~H"""
    <.section_header
      title="Color Swatches"
      description="Chooses the color of a page for people. scope_class/1 paints all that is inside with it."
      module="BlackboexWeb.Components.Shared.ColorSwatches"
    />
    <div class="space-y-10">
      <.showcase_block title="Example" code={@code_0}>
        <div class="space-y-4">
          <.color_swatches colors={~w(blue violet teal amber)} selected="violet" event="choose" />
          <div class={scope_class("violet")}><.button variant="primary">Its color</.button></div>
        </div>
      </.showcase_block>
    </div>
    """
  end
end
