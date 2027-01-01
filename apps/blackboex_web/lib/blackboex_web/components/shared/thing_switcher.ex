defmodule BlackboexWeb.Components.Shared.ThingSwitcher do
  @moduledoc """
  The name of the thing that is open. It opens a search of the things of the same kind, to go to
  another one. Part of `<.thing_header>`.
  """
  use BlackboexWeb, :live_component

  import BlackboexWeb.Components.TimeFormat
  import BlackboexWeb.Components.UI.InlineInput

  alias BlackboexWeb.Areas
  alias BlackboexWeb.Things

  @impl true
  def mount(socket), do: {:ok, close(socket)}

  # The things are read when the search opens, and not each time that the screen changes
  @impl true
  def handle_event("toggle", _params, %{assigns: %{open?: true}} = socket),
    do: {:noreply, close(socket)}

  def handle_event("toggle", _params, %{assigns: %{kind: kind, scope: scope}} = socket) do
    things = Enum.sort_by(Things.list(kind, scope), & &1.updated_at, {:desc, DateTime})

    {:noreply,
     assign(socket,
       open?: true,
       things: things,
       found: things,
       now: DateTime.utc_now(),
       create?: Things.allowed(kind, scope).create
     )}
  end

  def handle_event("close", _params, socket), do: {:noreply, close(socket)}

  def handle_event("search", %{"search" => search}, socket),
    do: {:noreply, assign(socket, found: matching(socket.assigns.things, search))}

  # Enter goes to the first one
  def handle_event("go", %{"search" => search}, socket) do
    case matching(socket.assigns.things, search) do
      [thing | _others] -> {:noreply, push_navigate(socket, to: address(socket.assigns, thing))}
      [] -> {:noreply, socket}
    end
  end

  defp close(socket), do: assign(socket, open?: false, things: [], found: [], create?: false)

  defp matching(things, search) do
    search = search |> String.trim() |> String.downcase()
    Enum.filter(things, &String.contains?(String.downcase(Things.name(&1)), search))
  end

  defp address(assigns, thing), do: Things.path(assigns.kind, assigns.base, thing)

  @impl true
  def render(assigns) do
    ~H"""
    <div
      class="relative min-w-0"
      phx-click-away={@open? && "close"}
      phx-window-keydown={@open? && "close"}
      phx-key="escape"
      phx-target={@myself}
    >
      <h1 class="min-w-0">
        <button
          type="button"
          class="flex max-w-full items-center gap-2 rounded-md px-1.5 py-1 text-sm font-semibold hover:bg-accent focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring"
          title={"Go to another #{@area.one}"}
          aria-haspopup="true"
          aria-expanded={to_string(@open?)}
          phx-click="toggle"
          phx-target={@myself}
          data-testid="thing-switch"
        >
          <.icon name={@area.icon} class={["size-4 shrink-0", "text-#{@area.color}"]} />
          <span class="truncate">{Things.name(@thing)}</span>
          <.icon name="hero-chevron-up-down-mini" class="size-4 shrink-0 text-muted-foreground" />
        </button>
      </h1>

      <div
        :if={@open?}
        class="absolute left-0 top-full z-50 mt-2 w-80 max-w-[calc(100vw-4rem)] overflow-hidden rounded-xl border bg-popover shadow-xl"
        data-role="thing-switcher"
      >
        <form
          id="thing-switcher-search"
          phx-change="search"
          phx-submit="go"
          phx-target={@myself}
          class="relative border-b p-2"
        >
          <.icon
            name="hero-magnifying-glass"
            class="absolute left-4.5 top-4.5 size-4 text-muted-foreground"
          />
          <.inline_input
            id="thing-switcher-input"
            name="search"
            value=""
            placeholder={"Search #{Areas.many(@area)}"}
            aria-label={"Search #{Areas.many(@area)}"}
            autocomplete="off"
            phx-debounce="100"
            phx-mounted={JS.focus()}
            class="pl-9"
          />
        </form>

        <ul class="max-h-72 overflow-y-auto p-1">
          <li :if={@found == []} class="px-3 py-6 text-center text-muted-caption">
            Nothing matches
          </li>
          <li :for={thing <- @found}>
            <.link
              navigate={address(assigns, thing)}
              aria-current={thing.id == @thing.id && "page"}
              class={[
                "flex items-center gap-2.5 rounded-md px-2 py-1.5 text-sm hover:bg-accent focus-visible:bg-accent focus-visible:outline-none",
                thing.id == @thing.id && "bg-accent/60"
              ]}
            >
              <.icon name={@area.icon} class={["size-4 shrink-0", "text-#{@area.color}"]} />
              <span class="min-w-0 flex-1 truncate">{Things.name(thing)}</span>
              <.icon
                :if={thing.id == @thing.id}
                name="hero-check-mini"
                class="size-4 shrink-0 text-primary"
              />
              <span :if={thing.id != @thing.id} class="shrink-0 text-2xs text-muted-foreground">
                {since(thing.updated_at, @now)}
              </span>
            </.link>
          </li>
        </ul>

        <div class="flex items-center justify-between border-t bg-muted/30 px-2 py-1.5">
          <.button variant="ghost" size="compact" navigate={@base}>
            All {Areas.many(@area)}
          </.button>
          <.button :if={@create?} variant="ghost" size="compact" navigate={"#{@base}/new"}>
            <.icon name="hero-plus-mini" class="size-4" /> New {@area.one}
          </.button>
        </div>
      </div>
    </div>
    """
  end
end
