defmodule BlackboexWeb.InterfaceLive.Index do
  @moduledoc "The forms or the chats of a project: a picture of each page, its flow and its use."
  use BlackboexWeb, :live_view

  on_mount BlackboexWeb.Hooks.ThingList
  @behaviour BlackboexWeb.Hooks.ThingList

  import BlackboexWeb.Components.DropdownMenu, only: [menu_item: 1]
  import BlackboexWeb.Components.Interfaces.InterfaceStatus
  import BlackboexWeb.Components.Interfaces.PagePicture
  import BlackboexWeb.Components.Shared.ColorSwatches, only: [scope_class: 1]
  import BlackboexWeb.Components.Shared.CopyLink
  import BlackboexWeb.Components.Shared.MiniBars
  import BlackboexWeb.Components.Shared.ThingCard
  import BlackboexWeb.Components.Shared.ThingList
  import BlackboexWeb.InterfaceLive.Helpers

  alias Blackboex.Flows
  alias Blackboex.Interfaces

  @days 14

  @impl BlackboexWeb.Hooks.ThingList
  def details(interfaces, _scope), do: Interfaces.use_counts(interfaces, @days)

  @impl BlackboexWeb.Hooks.ThingList
  def filters do
    [
      %{key: "published", label: "Published", match: & &1.published},
      %{key: "not-published", label: "Not published", match: &(not &1.published)}
    ]
  end

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    flows? = Flows.list_for_project(socket.assigns.current_scope.project.id) != []

    {:ok, socket |> assign_kind() |> assign(flows?: flows?)}
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <.thing_list list={@list}>
      <:card :let={interface}>
        <.thing_card
          list={@list}
          thing={interface}
          color="primary"
          class={scope_class(interface.color)}
        >
          <:preview>
            <.preview_sheet class="max-w-44 space-y-1.5">
              <.page_picture interface={interface} />
            </.preview_sheet>
          </:preview>
          <:subtitle>
            <span class="flex items-center gap-1">
              <.icon name="hero-arrow-path-micro" class="size-3 shrink-0 text-accent-violet" />
              <span class="truncate">{interface.flow.name}</span>
            </span>
          </:subtitle>
          <:status><.interface_status interface={interface} /></:status>
          <:menu>
            <.menu_item
              :if={interface.published}
              icon="hero-arrow-top-right-on-square-mini"
              href={public_url(interface)}
              target="_blank"
            >
              See the page
            </.menu_item>
            <.menu_item
              icon="hero-inbox-mini"
              navigate={"#{@base}/#{interface.id}/#{@about.uses_path}"}
            >
              {@about.uses_title}
            </.menu_item>
          </:menu>
          <.link
            navigate={"#{@base}/#{interface.id}/#{@about.uses_path}"}
            class="relative z-10 -m-1 flex items-end justify-between gap-3 rounded-lg p-1 hover:bg-muted/40"
          >
            <span>
              <span class="text-lg font-semibold leading-none tabular-nums" data-role="total">
                {@list.details[interface.id].total}
              </span>
              <span class="text-xs text-muted-foreground">
                {if @list.details[interface.id].total == 1, do: @about.use, else: @about.uses}
              </span>
            </span>
            <.mini_bars
              values={@list.details[interface.id].days}
              label={"#{@about.uses} in each of the last 14 days"}
              class="text-primary"
            />
          </.link>
          <:footer>
            <.access_label access={interface.access} />
            <span class="relative z-10 ml-auto -my-1.5">
              <.copy_button :if={interface.published} url={public_url(interface)} />
            </span>
          </:footer>
        </.thing_card>
      </:card>
      <:start>
        <.link
          :if={@flows?}
          navigate={"#{@base}/new"}
          class="inline-flex items-center gap-1.5 link-primary"
        >
          <.icon name="hero-arrow-path-mini" class="size-4" /> Or use a flow that you have
          <.icon name="hero-arrow-right-mini" class="size-4" />
        </.link>
      </:start>
    </.thing_list>
    """
  end
end
