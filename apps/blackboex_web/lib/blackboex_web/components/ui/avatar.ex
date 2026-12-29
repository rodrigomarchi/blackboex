defmodule BlackboexWeb.Components.Avatar do
  @moduledoc false
  use BlackboexWeb.Component

  attr :class, :string, default: nil
  attr :rest, :global
  slot :inner_block, required: false

  @spec avatar(map()) :: Phoenix.LiveView.Rendered.t()
  def avatar(assigns) do
    ~H"""
    <span
      class={classes(["relative h-10 w-10 shrink-0 overflow-hidden rounded-full", @class])}
      {@rest}
    >
      {render_slot(@inner_block)}
    </span>
    """
  end

  attr :class, :string, default: nil
  attr :rest, :global, include: ~w(alt src)

  @spec avatar_image(map()) :: Phoenix.LiveView.Rendered.t()
  def avatar_image(assigns) do
    ~H"""
    <img
      class={classes(["aspect-square h-full w-full hidden", @class])}
      {@rest}
      phx-update="ignore"
      onload="this.classList.remove('hidden')"
    />
    """
  end

  attr :class, :string, default: nil
  attr :rest, :global
  slot :inner_block, required: false

  @spec avatar_fallback(map()) :: Phoenix.LiveView.Rendered.t()
  def avatar_fallback(assigns) do
    ~H"""
    <span
      class={
        classes(["flex h-full w-full items-center justify-center rounded-full bg-muted", @class])
      }
      {@rest}
    >
      {render_slot(@inner_block)}
    </span>
    """
  end
end
