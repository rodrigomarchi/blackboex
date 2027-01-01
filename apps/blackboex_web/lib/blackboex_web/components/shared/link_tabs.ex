defmodule BlackboexWeb.Components.Shared.LinkTabs do
  @moduledoc "Tabs that are pages: each one is a link. For tabs inside a page use `underline_tabs`."
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Icon

  attr :tabs, :list,
    required: true,
    doc: "maps with `:key`, `:label`, `:icon`, `:path` and, if it has one, `:count`"

  attr :active, :any, required: true, doc: "the key of the page that is open"
  attr :size, :string, values: ~w(sm default), default: "default"

  @spec link_tabs(map()) :: Phoenix.LiveView.Rendered.t()
  def link_tabs(assigns) do
    ~H"""
    <nav class={[
      "inline-flex max-w-full items-center overflow-x-auto rounded-md bg-muted p-1 text-muted-foreground",
      if(@size == "sm", do: "h-8", else: "h-10")
    ]}>
      <.link
        :for={tab <- @tabs}
        navigate={tab.path}
        aria-current={if tab.key == @active, do: "page"}
        title={tab.label}
        class={[
          "inline-flex items-center justify-center gap-1.5 whitespace-nowrap rounded-sm font-medium ring-offset-background transition-all focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2",
          if(@size == "sm", do: "px-2.5 py-1 text-xs", else: "px-3 py-1.5 text-sm"),
          if(tab.key == @active,
            do: "bg-background text-foreground shadow-sm",
            else: "hover:bg-background/50"
          )
        ]}
      >
        <.icon name={tab.icon} class="size-3.5 shrink-0" />
        <%!-- On a phone many names do not fit, and the open one is enough --%>
        <span class={[length(@tabs) > 3 && tab.key != @active && "max-sm:sr-only"]}>{tab.label}</span>
        <span :if={tab[:count]} class="tabular-nums text-muted-foreground">{tab.count}</span>
      </.link>
    </nav>
    """
  end
end
