defmodule BlackboexWeb.Components.Shared.PillLink do
  @moduledoc "A small round link that chooses a part of a list: a filter or a category."
  use BlackboexWeb.Component

  attr :patch, :string, required: true
  attr :label, :string, required: true
  attr :current, :boolean, required: true
  attr :count, :integer, default: nil
  attr :rest, :global

  @spec pill_link(map()) :: Phoenix.LiveView.Rendered.t()
  def pill_link(assigns) do
    ~H"""
    <.link
      patch={@patch}
      aria-current={if @current, do: "true"}
      class={[
        "inline-flex h-8 items-center gap-1.5 rounded-full border px-3 text-xs transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring",
        if(@current,
          do: "border-primary bg-primary/10 text-foreground",
          else: "border-transparent text-muted-foreground hover:bg-muted/50 hover:text-foreground"
        )
      ]}
      {@rest}
    >
      {@label} <span :if={@count} class="tabular-nums opacity-70">{@count}</span>
    </.link>
    """
  end
end
