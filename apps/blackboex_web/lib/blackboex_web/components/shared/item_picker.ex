defmodule BlackboexWeb.Components.Shared.ItemPicker do
  @moduledoc """
  Chooses one item of a long list by its name. Shows the list with a search, and then the item.
  Events: `on_search` with `search`, `on_pick` with `id`, `on_change` to choose another one.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Button
  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.UI.InlineInput

  attr :id, :string, required: true
  attr :items, :list, required: true, doc: "maps with `:id`, `:name` and `:description`"
  attr :selected, :map, default: nil
  attr :search, :string, default: ""
  attr :placeholder, :string, default: "Search"
  attr :icon, :string, required: true
  attr :color, :string, default: "primary", doc: "of `icon_badge`"
  attr :locked, :boolean, default: false, doc: "the item cannot change"
  attr :on_search, :string, default: "search"
  attr :on_pick, :string, default: "pick"
  attr :on_change, :string, default: "change"

  @spec item_picker(map()) :: Phoenix.LiveView.Rendered.t()
  def item_picker(%{selected: %{}} = assigns) do
    ~H"""
    <div id={@id} class="flex items-center gap-3">
      <.icon_badge icon={@icon} color={@color} size="md" />
      <div class="min-w-0 flex-1">
        <p class="truncate text-sm font-semibold" data-role="picked">{@selected.name}</p>
        <p class="truncate text-muted-caption">{@selected.description}</p>
      </div>
      <.button :if={!@locked} variant="outline" size="compact" phx-click={@on_change}>
        Change
      </.button>
    </div>
    """
  end

  def item_picker(assigns) do
    # Another name than `:items`: when only the search changes, LiveView would keep the old list
    assigns = assign(assigns, :found, matching(assigns.items, assigns.search))

    ~H"""
    <div id={@id}>
      <form id={"#{@id}-search"} phx-change={@on_search} phx-submit={@on_search}>
        <.inline_input
          name="search"
          value={@search}
          placeholder={@placeholder}
          autocomplete="off"
          phx-debounce="150"
          aria-label={@placeholder}
        />
      </form>
      <ul class="mt-2 max-h-64 divide-y overflow-y-auto rounded-lg border">
        <li :if={@found == []} class="p-4 text-center text-muted-caption">No results.</li>
        <li :for={item <- @found}>
          <.button
            type="button"
            variant="ghost"
            size="list-item"
            class="gap-3 px-3 py-2"
            phx-click={@on_pick}
            phx-value-id={item.id}
          >
            <.icon_badge icon={@icon} color={@color} />
            <span class="min-w-0 flex-1">
              <span class="block truncate text-sm">{item.name}</span>
              <span class="block truncate text-muted-caption">{item.description}</span>
            </span>
            <.icon name="hero-chevron-right-mini" class="size-4 text-muted-foreground/50" />
          </.button>
        </li>
      </ul>
    </div>
    """
  end

  defp matching(items, search) do
    search = search |> String.trim() |> String.downcase()
    Enum.filter(items, &String.contains?(String.downcase(&1.name), search))
  end
end
