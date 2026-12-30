defmodule BlackboexWeb.Components.Shared.LinkTile do
  @moduledoc "A card that is a link: a picture, a title and a line that says what comes next."
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Icon

  attr :navigate, :string, required: true
  attr :title, :string, required: true
  attr :description, :string, default: nil
  attr :dashed, :boolean, default: false, doc: "for something that does not exist yet"
  attr :rest, :global
  slot :media, required: true

  @spec link_tile(map()) :: Phoenix.LiveView.Rendered.t()
  def link_tile(assigns) do
    ~H"""
    <.link
      navigate={@navigate}
      class={[
        "group flex items-center gap-4 rounded-lg border bg-card p-4 transition-colors hover:border-primary",
        @dashed && "border-dashed"
      ]}
      {@rest}
    >
      {render_slot(@media)}
      <div class="min-w-0 flex-1">
        <p class="text-sm font-semibold">{@title}</p>
        <p :if={@description} class="text-muted-caption">{@description}</p>
      </div>
      <.icon
        name="hero-arrow-right-mini"
        class="size-4 shrink-0 text-muted-foreground transition-transform group-hover:translate-x-0.5 group-hover:text-foreground"
      />
    </.link>
    """
  end
end
