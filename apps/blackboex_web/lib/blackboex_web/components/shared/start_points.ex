defmodule BlackboexWeb.Components.Shared.StartPoints do
  @moduledoc """
  The ways to start a new thing, from `BlackboexWeb.Starters`. An empty list and `/new` show the
  same ones.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.Shared.LinkTile

  alias BlackboexWeb.Starters

  attr :kind, :atom, required: true
  attr :path, :string, required: true, doc: "of `/new`"
  slot :inner_block, doc: "other ways to start"

  @spec start_points(map()) :: Phoenix.LiveView.Rendered.t()
  def start_points(assigns) do
    assigns =
      assign(assigns, about: Starters.about(assigns.kind), starters: Starters.all(assigns.kind))

    ~H"""
    <div class="mx-auto max-w-3xl py-6" data-role="start-points">
      <h2 class="text-2xl font-semibold tracking-tight">{@about.lead}</h2>
      <p class="mt-2 max-w-xl text-sm text-muted-foreground">{@about.text}</p>
      <div class="mt-6 grid gap-3 sm:grid-cols-2">
        <.link_tile
          :for={starter <- @starters}
          navigate={"#{@path}/#{starter.id}"}
          title={starter.name}
          description={starter.about}
          data-starter={starter.id}
        >
          <:media><.icon_badge icon={starter.icon} color={starter.color} size="md" /></:media>
        </.link_tile>
      </div>
      <div :if={@inner_block != []} class="mt-10">{render_slot(@inner_block)}</div>
    </div>
    """
  end
end
