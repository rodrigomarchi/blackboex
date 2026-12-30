defmodule BlackboexWeb.Components.Shared.FilterTabs do
  @moduledoc """
  Filters of a list, each with an icon and how many it has. Each one is a link, so the address
  keeps the choice. They take the whole width: for pages use `link_tabs`.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Icon

  attr :filters, :list,
    required: true,
    doc: "maps with `:key`, `:label`, `:icon`, `:icon_class`, `:count` and `:path`"

  attr :active, :any, required: true, doc: "the key of the filter that is on"
  attr :label, :string, required: true, doc: "read by screen readers"

  @spec filter_tabs(map()) :: Phoenix.LiveView.Rendered.t()
  def filter_tabs(assigns) do
    ~H"""
    <nav class="grid auto-cols-fr grid-flow-col gap-1" aria-label={@label}>
      <.link
        :for={filter <- @filters}
        patch={filter.path}
        aria-current={if filter.key == @active, do: "true"}
        data-filter={filter.key}
        class={[
          "flex flex-col items-center gap-0.5 rounded-lg border px-1 py-2 transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring",
          if(filter.key == @active,
            do: "border-primary bg-primary/10 text-foreground",
            else: "border-transparent text-muted-foreground hover:bg-muted/50 hover:text-foreground"
          )
        ]}
      >
        <span class="flex items-center gap-1 text-sm font-semibold tabular-nums">
          <.icon
            name={filter.icon}
            class={"size-3.5 #{if filter.count == 0, do: "opacity-40", else: filter.icon_class}"}
          />
          {filter.count}
        </span>
        <span class="text-2xs">{filter.label}</span>
      </.link>
    </nav>
    """
  end
end
