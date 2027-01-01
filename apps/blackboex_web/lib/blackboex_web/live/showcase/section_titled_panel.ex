defmodule BlackboexWeb.Showcase.Sections.TitledPanel do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.TitledPanel
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.titled_panel title="Runs next" icon="hero-calendar-days" icon_class="text-accent-cyan" count={2} path="#">
    <p class="p-4 text-sm">The content goes to the edges.</p>
  </.titled_panel>
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0)

    ~H"""
    <.section_header
      title="Titled Panel"
      description="A panel with an icon and a title at the top, for one subject of a page."
      module="BlackboexWeb.Components.Shared.TitledPanel"
    />
    <.showcase_block title="Example" code={@code_0}>
      <.titled_panel
        title="Runs next"
        icon="hero-calendar-days"
        icon_class="text-accent-cyan"
        count={2}
        path="#"
      >
        <p class="p-4 text-sm">The content goes to the edges.</p>
      </.titled_panel>
    </.showcase_block>
    """
  end
end
