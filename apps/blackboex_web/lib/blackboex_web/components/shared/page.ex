defmodule BlackboexWeb.Components.Shared.Page do
  @moduledoc """
  Layout primitives for normal content pages (app layout).

  `.page_header/1` is the single unified header bar for the entire platform —
  same visual as editor toolbars (h-12, border-b, bg-card). Supports two modes:

    * Content pages: pass `icon` + `title` (no back navigation)
    * Editor pages: pass `back_path` + `title` (shows back arrow instead of icon)

  `.page/1` is the scrollable content area below the header — owns padding,
  max-width, and vertical spacing.

  `.page_section/1` is a lightweight grouping element for subsections.

  ## Content page example

      <.page_header icon="hero-bolt" icon_class="text-accent-amber" title="APIs">
        <:actions>
          <.button variant="primary">Create API</.button>
        </:actions>
      </.page_header>
      <.page>
        <.card>...</.card>
      </.page>

  ## Editor page example

      <.page_header back_path={~p"/pages"} back_label="Pages" title={@page.title}>
        <:badge><.badge variant="secondary">draft</.badge></:badge>
        <:actions>
          <.button phx-click="save">Save</.button>
        </:actions>
      </.page_header>
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Button
  import BlackboexWeb.Components.Icon

  attr :title, :string, default: nil
  attr :back_path, :string, default: nil
  attr :back_label, :string, default: "Back"
  attr :icon, :string, default: nil
  attr :icon_class, :string, default: nil
  attr :class, :any, default: nil

  slot :heading, doc: "in place of the title"
  slot :badge
  slot :actions, doc: "`<.header_action>` and buttons. On a phone they go below the title"

  @spec page_header(map()) :: Phoenix.LiveView.Rendered.t()
  def page_header(assigns) do
    ~H"""
    <header class={
      classes([
        "flex min-h-12 shrink-0 flex-wrap items-center gap-x-3 gap-y-2 border-b bg-card px-4 py-1.5",
        "sm:h-12 sm:flex-nowrap sm:py-0",
        @class
      ])
    }>
      <.link
        :if={@back_path}
        navigate={@back_path}
        class="p-1 rounded text-muted-foreground hover:text-foreground hover:bg-accent"
        title={@back_label}
      >
        <.icon name="hero-arrow-left" class="size-4" />
      </.link>

      <.icon :if={@icon && !@back_path} name={@icon} class={["size-4 shrink-0", @icon_class]} />

      {render_slot(@heading)}
      <h1 :if={@heading == []} class="text-sm font-semibold truncate">{@title}</h1>

      {render_slot(@badge)}

      <div
        :if={@actions != []}
        class="ml-auto flex flex-wrap items-center justify-end gap-1 sm:shrink-0 sm:flex-nowrap sm:gap-2"
      >
        {render_slot(@actions)}
      </div>
    </header>
    """
  end

  attr :icon, :string, required: true
  attr :label, :string, required: true
  attr :color, :string, default: "text-muted-foreground"
  attr :on, :boolean, default: false, doc: "what it opens is open"
  attr :rest, :global, include: ~w(navigate patch href)

  @doc "Something to do in a header. Only its icon shows when the window is not wide."
  @spec header_action(map()) :: Phoenix.LiveView.Rendered.t()
  def header_action(assigns) do
    ~H"""
    <.button
      variant={if @on, do: "secondary", else: "ghost"}
      size="sm"
      class="max-sm:px-2"
      title={@label}
      {@rest}
    >
      <.icon name={@icon} class={["size-4", @color]} />
      <span class="max-xl:sr-only">{@label}</span>
    </.button>
    """
  end

  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  @spec page(map()) :: Phoenix.LiveView.Rendered.t()
  def page(assigns) do
    ~H"""
    <div class={classes(["flex-1 overflow-y-auto", @class])} {@rest}>
      <div class="mx-auto max-w-6xl px-4 py-6 md:px-6 md:py-8 space-y-6">
        {render_slot(@inner_block)}
      </div>
    </div>
    """
  end

  attr :spacing, :string, values: ~w(tight default loose), default: "default"
  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  @spec page_section(map()) :: Phoenix.LiveView.Rendered.t()
  def page_section(assigns) do
    ~H"""
    <section class={classes([spacing_class(@spacing), @class])} {@rest}>
      {render_slot(@inner_block)}
    </section>
    """
  end

  defp spacing_class("tight"), do: "space-y-3"
  defp spacing_class("default"), do: "space-y-4"
  defp spacing_class("loose"), do: "space-y-6"
end
