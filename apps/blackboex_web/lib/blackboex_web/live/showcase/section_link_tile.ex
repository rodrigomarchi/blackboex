defmodule BlackboexWeb.Showcase.Sections.LinkTile do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.Shared.LinkTile
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <div class="grid gap-3 sm:grid-cols-2">
    <.link_tile navigate="/showcase" title="Every morning" description="A report at 09:00">
      <:media><.icon_badge icon="hero-sun" color="accent-amber" size="md" /></:media>
    </.link_tile>
    <.link_tile navigate="/showcase" title="Add a schedule" dashed>
      <:media><.icon_badge icon="hero-plus" size="md" /></:media>
    </.link_tile>
  </div>
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0)

    ~H"""
    <.section_header
      title="Link Tile"
      description="A card that is a link: a picture, a title and a line that says what comes next."
      module="BlackboexWeb.Components.Shared.LinkTile"
    />
    <div class="space-y-10">
      <.showcase_block title="Basic and dashed" code={@code_0}>
        <div class="grid gap-3 sm:grid-cols-2">
          <.link_tile navigate="/showcase" title="Every morning" description="A report at 09:00">
            <:media><.icon_badge icon="hero-sun" color="accent-amber" size="md" /></:media>
          </.link_tile>
          <.link_tile navigate="/showcase" title="Add a schedule" dashed>
            <:media><.icon_badge icon="hero-plus" size="md" /></:media>
          </.link_tile>
        </div>
      </.showcase_block>
    </div>
    """
  end
end
