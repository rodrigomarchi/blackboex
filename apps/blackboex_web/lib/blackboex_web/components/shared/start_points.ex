defmodule BlackboexWeb.Components.Shared.StartPoints do
  @moduledoc """
  The ways to start a new thing, from `BlackboexWeb.Starters`. An empty list and `/new` show the
  same ones. When there are many ready ones, they have a category, and an empty list shows a few.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.Shared.LinkTile
  import BlackboexWeb.Components.Shared.PillLink

  alias BlackboexWeb.Components.Helpers
  alias BlackboexWeb.Starters

  @few 6

  attr :kind, :atom, required: true
  attr :base, :string, required: true, doc: "the address of the area"
  attr :category, :string, default: nil
  attr :params, :list, default: [], doc: "what the next step also needs in its address"
  attr :all, :boolean, default: false, doc: "every ready one, and not only some"
  slot :inner_block, doc: "other ways to start"

  @spec start_points(map()) :: Phoenix.LiveView.Rendered.t()
  def start_points(assigns) do
    {ready, ways} = Enum.split_with(Starters.all(assigns.kind), & &1[:category])
    chosen = Enum.filter(ready, &(assigns.category in [nil, &1.category]))

    assigns =
      assign(assigns,
        about: Starters.about(assigns.kind),
        ways: ways,
        total: length(ready),
        categories: ready |> Enum.map(& &1.category) |> Enum.uniq(),
        ready: if(assigns.all, do: chosen, else: Enum.take(chosen, @few))
      )

    ~H"""
    <div class="mx-auto max-w-4xl py-6" data-role="start-points">
      <h2 class="text-2xl font-semibold tracking-tight">{@about.lead}</h2>
      <p class="mt-2 max-w-xl text-sm text-muted-foreground">{@about.text}</p>
      <div class={["mt-6 grid grid-cols-1 gap-3 sm:grid-cols-2", @total > 0 && "lg:grid-cols-3"]}>
        <.start_tile :for={starter <- @ways} starter={starter} base={@base} params={@params} />
      </div>

      <section :if={@total > 0} class="mt-10" data-role="ready-to-use">
        <div class="mb-4 flex flex-wrap items-center gap-x-4 gap-y-3">
          <h3 class="text-sm font-semibold">Or one that already works</h3>
          <nav :if={@all} class="flex flex-wrap gap-1" aria-label="Categories">
            <.pill_link
              :for={name <- [nil | @categories]}
              patch={Helpers.with_params("#{@base}/new", [{:category, name} | @params])}
              label={name || "All"}
              current={@category == name}
            />
          </nav>
        </div>
        <div class="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-3">
          <.start_tile :for={starter <- @ready} starter={starter} base={@base} params={@params} />
        </div>
        <.link
          :if={!@all}
          navigate={"#{@base}/new"}
          class="mt-4 inline-flex items-center gap-1 link-primary"
        >
          See all {@total} <.icon name="hero-arrow-right-mini" class="size-4" />
        </.link>
      </section>
      <div :if={@inner_block != []} class="mt-10">{render_slot(@inner_block)}</div>
    </div>
    """
  end

  attr :starter, :map, required: true
  attr :base, :string, required: true
  attr :params, :list, required: true

  defp start_tile(assigns) do
    ~H"""
    <.link_tile
      navigate={path(@starter, @base, @params)}
      title={@starter.name}
      description={@starter.about}
      data-starter={@starter.id}
    >
      <:media><.icon_badge icon={@starter.icon} color={@starter.color} size="md" /></:media>
    </.link_tile>
    """
  end

  defp path(%{to: to}, base, _params), do: "#{base}/#{to}"
  defp path(%{id: id}, base, params), do: Helpers.with_params("#{base}/new/#{id}", params)
end
