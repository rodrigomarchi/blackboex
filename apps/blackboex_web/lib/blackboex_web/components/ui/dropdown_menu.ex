defmodule BlackboexWeb.Components.DropdownMenu do
  @moduledoc "A menu that opens under a button. `<.menu_item>` is one thing to do or a place to go."
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Icon

  alias Phoenix.LiveView.JS

  @doc """
  Render dropdown menu

  ## Examples:

      <.dropdown_menu>
        <.dropdown_menu_trigger>
          <.button variant="outline">Open</.button>
        </.dropdown_menu_trigger>

        <.dropdown_menu_content class="w-44 rounded-lg border bg-popover p-1 shadow-lg">
          <.menu_item icon="hero-pencil-mini" phx-click="rename">Rename</.menu_item>
          <.menu_item icon="hero-trash-mini" danger phx-click="delete">Delete</.menu_item>
        </.dropdown_menu_content>
      </.dropdown_menu>
  """

  attr :class, :string, default: nil
  slot :inner_block, required: true
  attr :rest, :global

  @spec dropdown_menu(map()) :: Phoenix.LiveView.Rendered.t()
  def dropdown_menu(assigns) do
    ~H"""
    <div class={classes(["relative group inline-block", @class])} {@rest}>
      {render_slot(@inner_block)}
    </div>
    """
  end

  attr :class, :string, default: nil
  attr :as_tag, :any, default: "div"
  slot :inner_block, required: true

  attr :rest, :global, include: ~w(type)

  @spec dropdown_menu_trigger(map()) :: Phoenix.LiveView.Rendered.t()
  def dropdown_menu_trigger(assigns) do
    ~H"""
    <.dynamic
      tag={@as_tag}
      class={classes(["dropdown-menu-trigger peer", @class])}
      data-state="closed"
      {@rest}
      phx-click={toggle()}
      phx-click-away={hide()}
    >
      {render_slot(@inner_block)}
    </.dynamic>
    """
  end

  attr :class, :string, default: nil
  attr :side, :string, values: ["top", "right", "bottom", "left"], default: "bottom"
  attr :align, :string, values: ["start", "center", "end"], default: "start"
  slot :inner_block, required: true
  attr :rest, :global

  @spec dropdown_menu_content(map()) :: Phoenix.LiveView.Rendered.t()
  def dropdown_menu_content(assigns) do
    assigns =
      assign(assigns, :variant_class, side_variant(assigns.side, assigns.align))

    ~H"""
    <div
      class={[
        "z-50 animate-in peer-data-[state=closed]:fade-out-0 peer-data-[state=open]:fade-in-0 peer-data-[state=closed]:zoom-out-95 peer-data-[state=open]:zoom-in-95 peer-data-[side=bottom]:slide-in-from-top-2 peer-data-[side=left]:slide-in-from-right-2 peer-data-[side=right]:slide-in-from-left-2 peer-data-[side=top]:slide-in-from-bottom-2",
        "absolute peer-data-[state=closed]:hidden",
        @variant_class,
        @class
      ]}
      {@rest}
    >
      <div class="">
        {render_slot(@inner_block)}
      </div>
    </div>
    """
  end

  attr :icon, :string, required: true
  attr :danger, :boolean, default: false, doc: "for what has no way back"
  attr :rest, :global, include: ~w(navigate patch href target method)
  slot :inner_block, required: true

  @spec menu_item(map()) :: Phoenix.LiveView.Rendered.t()
  def menu_item(assigns) do
    ~H"""
    <.link
      class={[
        "flex w-full items-center gap-2 rounded-sm px-2 py-1.5 text-left text-sm hover:bg-accent focus-visible:bg-accent focus-visible:outline-none",
        @danger && "text-destructive"
      ]}
      {@rest}
    >
      <.icon
        name={@icon}
        class={["size-4 shrink-0", if(@danger, do: "text-destructive", else: "text-muted-foreground")]}
      />
      {render_slot(@inner_block)}
    </.link>
    """
  end

  defp toggle(js \\ %JS{}) do
    JS.toggle_attribute(js, {"data-state", "open", "closed"})
  end

  defp hide(js \\ %JS{}) do
    JS.set_attribute(js, {"data-state", "closed"})
  end
end
