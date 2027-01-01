defmodule BlackboexWeb.Components.Shared.ThingSwitcher do
  @moduledoc """
  The name of the thing that is open. It opens a search of the things of the same kind, to go to
  another one. `<.thing_header>` has one, and the menu has the one of the projects, with the kind
  `:projects`: it stays in the same area, and also goes to the other organizations.
  """
  use BlackboexWeb, :live_component

  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.TimeFormat
  import BlackboexWeb.Components.UI.InlineInput

  alias Blackboex.Organizations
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
       organizations: organizations(kind, scope),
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

  defp close(socket) do
    assign(socket, open?: false, things: [], found: [], organizations: [], create?: false)
  end

  defp organizations(:projects, %{user: user, organization: current}) do
    user |> Organizations.list_user_organizations() |> Enum.reject(&(&1.id == current.id))
  end

  defp organizations(_kind, _scope), do: []

  defp matching(things, search) do
    search = search |> String.trim() |> String.downcase()
    Enum.filter(things, &String.contains?(String.downcase(Things.name(&1)), search))
  end

  # From the tables of a project to the tables of the other one
  defp address(%{kind: :projects, scope: scope} = assigns, project) do
    here = if scope.project, do: Areas.current(Areas.project(), assigns.path)
    Things.path(:projects, assigns.base, project) <> if(here, do: here.path, else: "")
  end

  defp address(assigns, thing), do: Things.path(assigns.kind, assigns.base, thing)

  defp current?(%{thing: %{id: id}}, %{id: id}), do: true
  defp current?(_assigns, _thing), do: false

  @impl true
  def render(assigns) do
    ~H"""
    <div
      class="relative min-w-0"
      data-role={if @kind == :projects, do: "project-switcher", else: "thing-switcher"}
      phx-click-away={@open? && "close"}
      phx-window-keydown={@open? && "close"}
      phx-key="escape"
      phx-target={@myself}
    >
      <button
        :if={@kind == :projects}
        type="button"
        class="flex w-full items-center gap-2.5 rounded-lg border bg-background/50 px-2.5 py-2 text-left transition-colors hover:border-primary focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring"
        title="Go to another project"
        aria-haspopup="true"
        aria-expanded={to_string(@open?)}
        phx-click="toggle"
        phx-target={@myself}
        data-testid="project-switch"
      >
        <.icon_badge icon={if @thing, do: @area.icon, else: "hero-building-office-2"} />
        <span class="min-w-0 flex-1">
          <span class="block truncate text-2xs text-muted-foreground">
            {if @thing, do: @scope.organization.name, else: "Organization"}
          </span>
          <span class="block truncate text-sm font-semibold">
            {if @thing, do: @thing.name, else: @scope.organization.name}
          </span>
        </span>
        <.icon name="hero-chevron-up-down-mini" class="size-4 shrink-0 text-muted-foreground" />
      </button>

      <h1 :if={@kind != :projects} class="min-w-0">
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
        data-role="switcher-list"
      >
        <form
          id={"#{@id}-search"}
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
            id={"#{@id}-input"}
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
              aria-current={current?(assigns, thing) && "page"}
              class={[
                "flex items-center gap-2.5 rounded-md px-2 py-1.5 text-sm hover:bg-accent focus-visible:bg-accent focus-visible:outline-none",
                current?(assigns, thing) && "bg-accent/60"
              ]}
            >
              <.icon name={@area.icon} class={["size-4 shrink-0", "text-#{@area.color}"]} />
              <span class="min-w-0 flex-1 truncate">{Things.name(thing)}</span>
              <.icon
                :if={current?(assigns, thing)}
                name="hero-check-mini"
                class="size-4 shrink-0 text-primary"
              />
              <span :if={!current?(assigns, thing)} class="shrink-0 text-2xs text-muted-foreground">
                {since(thing.updated_at, @now)}
              </span>
            </.link>
          </li>
        </ul>

        <ul :if={@organizations != []} class="border-t p-1" data-role="other-organizations">
          <li class="px-2 pb-1 pt-1.5 text-2xs text-muted-foreground">Other organizations</li>
          <li :for={organization <- @organizations}>
            <.link
              navigate={"/orgs/#{organization.slug}/projects"}
              class="flex items-center gap-2.5 rounded-md px-2 py-1.5 text-sm hover:bg-accent focus-visible:bg-accent focus-visible:outline-none"
            >
              <.icon name="hero-building-office-2" class="size-4 shrink-0 text-accent-blue" />
              <span class="truncate">{organization.name}</span>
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
