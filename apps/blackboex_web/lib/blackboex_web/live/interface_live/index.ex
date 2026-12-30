defmodule BlackboexWeb.InterfaceLive.Index do
  @moduledoc """
  The forms or the chats of a project, and the ways to make another one: ready to use, or from a
  flow.
  """
  use BlackboexWeb, :live_view

  on_mount {BlackboexWeb.Hooks.ConfirmDialog, BlackboexWeb.InterfaceLive.Helpers}

  import BlackboexWeb.Components.Interfaces.InterfaceCard
  import BlackboexWeb.Components.Interfaces.PagePicture
  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.Shared.ItemPicker
  import BlackboexWeb.Components.UI.SectionHeading
  import BlackboexWeb.InterfaceLive.Helpers

  alias Blackboex.Flows
  alias Blackboex.Interfaces

  @days 14

  @impl true
  def mount(_params, _session, socket) do
    scope = socket.assigns.current_scope
    %{assigns: %{about: about}} = socket = assign_kind(socket)

    {:ok,
     socket
     |> assign(
       page_title: about.title,
       starters: Interfaces.starters(about.kind),
       flows: Flows.list_for_project(scope.project.id, limit: 1000),
       search: ""
     )
     |> load()}
  end

  @impl true
  def handle_params(_params, _uri, socket),
    do: {:noreply, assign(socket, new?: socket.assigns.live_action in [:new_form, :new_chat])}

  @impl true
  def handle_event("start_from", %{"id" => id}, socket) do
    %{about: about, current_scope: %{project: project, user: user}} = socket.assigns
    created(socket, Interfaces.create_from_starter(project, user, about.kind, id))
  end

  def handle_event("search_flows", %{"search" => search}, socket),
    do: {:noreply, assign(socket, search: search)}

  def handle_event("pick_flow", %{"id" => id}, socket) do
    case Enum.find(socket.assigns.flows, &(&1.id == id)) do
      nil -> {:noreply, put_flash(socket, :error, "Flow not found.")}
      flow -> created(socket, Interfaces.create(flow, socket.assigns.about.kind))
    end
  end

  def handle_event("delete", %{"id" => id}, socket) do
    {:noreply,
     with_interface(socket, id, fn interface ->
       {:ok, _interface} = Interfaces.delete(interface)
       socket |> put_flash(:info, "#{interface.title} deleted.") |> load()
     end)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header
      icon={@about.icon}
      icon_class={"text-#{@about.color}"}
      title={if @new?, do: "New #{@about.name}", else: @about.title}
      back_path={@new? && @base}
      back_label={"All #{String.downcase(@about.title)}"}
    >
      <:actions>
        <.button
          :if={!@new? and @interfaces != []}
          variant="primary"
          size="sm"
          patch={"#{@base}/new"}
          data-testid="interface-new"
        >
          <.icon name="hero-plus" class="size-4" /> New {@about.name}
        </.button>
      </:actions>
    </.page_header>

    <.page>
      <.start_points
        :if={@new? or @interfaces == []}
        about={@about}
        starters={@starters}
        flows={@flows}
        search={@search}
      />

      <div
        :if={!@new? and @interfaces != []}
        class="grid gap-5 md:grid-cols-2 xl:grid-cols-3"
      >
        <.interface_card
          :for={interface <- @interfaces}
          interface={interface}
          path={"#{@base}/#{interface.id}"}
          uses_path={"#{@base}/#{interface.id}/#{@about.uses_path}"}
          url={public_url(interface)}
          count={@counts[interface.id]}
          unit={if @counts[interface.id].total == 1, do: @about.use, else: @about.uses}
        >
          <:picture><.page_picture interface={interface} /></:picture>
          <:actions>
            <.button
              variant="ghost-muted"
              size="icon-sm"
              phx-click="request_confirm"
              phx-value-action="delete"
              phx-value-id={interface.id}
              phx-value-name={interface.title}
              title="Delete"
              aria-label="Delete"
              class="hover:text-destructive"
            >
              <.icon name="hero-trash" class="size-4" />
            </.button>
          </:actions>
        </.interface_card>
      </div>

      <.confirm_dialog
        :if={@confirm}
        title={@confirm.title}
        description={@confirm.description}
        variant={@confirm.variant}
        confirm_label={@confirm.confirm_label}
        on_confirm={JS.push(@confirm.event, value: @confirm.meta)}
      />
    </.page>
    """
  end

  attr :about, :map, required: true
  attr :starters, :list, required: true
  attr :flows, :list, required: true
  attr :search, :string, required: true

  defp start_points(assigns) do
    ~H"""
    <div class="mx-auto max-w-3xl space-y-10 py-6" data-role="start-points">
      <section>
        <h2 class="text-2xl font-semibold tracking-tight">{@about.lead}</h2>
        <p class="mt-2 max-w-xl text-sm text-muted-foreground">
          {@about.about}
        </p>
        <div class="mt-6 grid gap-3 sm:grid-cols-2">
          <button
            :for={starter <- @starters}
            type="button"
            phx-click="start_from"
            phx-value-id={starter.id}
            data-starter={starter.id}
            class="group flex items-center gap-4 rounded-lg border bg-card p-4 text-left transition-colors hover:border-primary focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring"
          >
            <.icon_badge icon={starter.icon} color={starter.color} size="md" />
            <span class="min-w-0 flex-1">
              <span class="block text-sm font-semibold">{starter.name}</span>
              <span class="block text-muted-caption">{starter.description}</span>
            </span>
            <.icon
              name="hero-plus-mini"
              class="size-4 shrink-0 text-muted-foreground group-hover:text-foreground"
            />
          </button>
        </div>
      </section>

      <section :if={@flows != []}>
        <.section_heading icon="hero-arrow-path" icon_class="size-4 text-accent-violet">
          Or from a flow that you have
        </.section_heading>
        <p class="mb-3 mt-1 text-muted-caption">
          {@about.from_flow}
        </p>
        <.item_picker
          id="interface-flow"
          items={@flows}
          search={@search}
          placeholder="Search flows"
          icon="hero-arrow-path"
          color="accent-violet"
          on_search="search_flows"
          on_pick="pick_flow"
        />
      </section>
    </div>
    """
  end

  defp created(socket, {:ok, interface}),
    do: {:noreply, push_navigate(socket, to: "#{socket.assigns.base}/#{interface.id}")}

  defp created(socket, {:error, _reason}),
    do: {:noreply, put_flash(socket, :error, "It could not be created.")}

  defp load(socket) do
    %{about: about, current_scope: scope} = socket.assigns
    interfaces = Interfaces.list(scope.project.id, about.kind)
    assign(socket, interfaces: interfaces, counts: Interfaces.use_counts(interfaces, @days))
  end
end
