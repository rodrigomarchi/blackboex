defmodule BlackboexWeb.Components.Shared.StatusStrip do
  @moduledoc "The last results of something that repeats, one bar for each. A bar opens its page."
  use BlackboexWeb.Component

  import BlackboexWeb.Components.StatusHelpers, only: [execution_status_dot: 1]

  attr :items, :list, required: true, doc: "oldest first: maps with `:status`, `:title`, `:path`"
  attr :size, :integer, default: 14, doc: "how many bars there is room for"

  @spec status_strip(map()) :: Phoenix.LiveView.Rendered.t()
  def status_strip(assigns) do
    ~H"""
    <div class="flex h-6 items-stretch gap-0.5" data-role="status-strip">
      <span :for={_ <- 1..(@size - length(@items))//1} class="w-1.5 rounded-sm bg-muted/50" />
      <.link
        :for={item <- @items}
        navigate={item.path}
        title={item.title}
        data-status={item.status}
        class={[
          "w-1.5 rounded-sm transition-transform hover:scale-y-125",
          execution_status_dot(item.status)
        ]}
      >
        <span class="sr-only">{item.title}</span>
      </.link>
    </div>
    """
  end
end
