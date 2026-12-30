defmodule BlackboexWeb.KnowledgeLive.Index do
  @moduledoc "The collections of documents of a project, and whether their documents are ready."
  use BlackboexWeb, :live_view

  on_mount {BlackboexWeb.Hooks.ConfirmDialog, BlackboexWeb.KnowledgeLive.Helpers}

  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.Shared.LinkTile
  import BlackboexWeb.Components.Shared.Panel
  import BlackboexWeb.KnowledgeLive.Helpers

  alias Blackboex.Knowledge
  alias BlackboexWeb.KnowledgeLive.Starters

  @refresh_ms 10_000

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: :timer.send_interval(@refresh_ms, :refresh)
    base = project_path(socket.assigns.current_scope, "/knowledge")

    {:ok,
     socket |> assign(page_title: "Knowledge", base: base, starters: Starters.all()) |> load()}
  end

  @impl true
  def handle_info(:refresh, socket), do: {:noreply, load(socket)}

  @impl true
  def handle_event("delete_collection", %{"id" => id}, socket) do
    {:noreply,
     with_collection(socket, id, fn collection ->
       {:ok, _collection} = Knowledge.delete(collection)
       socket |> put_flash(:info, "#{collection.name} deleted.") |> load()
     end)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header icon="hero-book-open" icon_class="text-accent-amber" title="Knowledge">
      <:actions>
        <.button
          :if={@collections != []}
          variant="primary"
          size="sm"
          navigate={"#{@base}/new"}
          data-testid="collection-new"
        >
          <.icon name="hero-plus" class="size-4" /> New collection
        </.button>
      </:actions>
    </.page_header>

    <.page>
      <.no_collections :if={@collections == []} base={@base} starters={@starters} />

      <div :if={@collections != []} class="grid gap-4 md:grid-cols-2 xl:grid-cols-3">
        <.collection_card
          :for={collection <- @collections}
          collection={collection}
          base={@base}
          counts={@counts[collection.id] || %{}}
        />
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

  attr :collection, :map, required: true
  attr :base, :string, required: true
  attr :counts, :map, required: true

  defp collection_card(assigns) do
    assigns = assign(assigns, :total, assigns.counts |> Map.values() |> Enum.sum())

    ~H"""
    <.panel
      class="relative flex flex-col gap-4 transition-colors hover:border-accent-amber"
      data-role="collection-card"
      data-id={@collection.id}
    >
      <div class="flex items-start gap-3">
        <.icon_badge icon="hero-book-open" color="accent-amber" size="md" />
        <div class="min-w-0 flex-1">
          <.link
            navigate={"#{@base}/#{@collection.id}"}
            class="block truncate text-sm font-semibold after:absolute after:inset-0"
          >
            {@collection.name}
          </.link>
          <p class="line-clamp-2 text-muted-caption">{@collection.description}</p>
        </div>
        <div class="text-right">
          <p class="text-lg font-semibold leading-tight tabular-nums" data-role="document-count">
            {@total}
          </p>
          <p class="text-2xs text-muted-foreground">
            {if @total == 1, do: "document", else: "documents"}
          </p>
        </div>
      </div>
      <div class="mt-auto flex items-center gap-3 text-xs text-muted-foreground">
        <span class="flex items-center gap-1.5">
          <.icon name="hero-language-mini" class="size-4" /> Words
        </span>
        <span :if={Knowledge.by_meaning?(@collection)} class="flex items-center gap-1.5">
          <.icon name="hero-light-bulb-mini" class="size-4 text-accent-sky" /> Meaning
        </span>
        <span :if={@counts["waiting"]} class="flex items-center gap-1.5">
          <.icon name="hero-arrow-path-mini" class="size-4 text-accent-sky motion-safe:animate-spin" />
          {@counts["waiting"]} reading
        </span>
        <span :if={@counts["failed"]} class="flex items-center gap-1.5 text-destructive">
          <.icon name="hero-exclamation-circle-mini" class="size-4" /> {@counts["failed"]} failed
        </span>
        <span class="relative z-10 ml-auto flex gap-1">
          <.button
            variant="ghost-muted"
            size="icon-sm"
            navigate={"#{@base}/#{@collection.id}/settings"}
            title="Settings"
            aria-label="Settings"
          >
            <.icon name="hero-cog-6-tooth" class="size-4" />
          </.button>
          <.button
            variant="ghost-muted"
            size="icon-sm"
            phx-click="request_confirm"
            phx-value-action="delete_collection"
            phx-value-id={@collection.id}
            phx-value-name={@collection.name}
            title="Delete"
            aria-label="Delete"
            class="hover:text-destructive"
          >
            <.icon name="hero-trash" class="size-4" />
          </.button>
        </span>
      </div>
    </.panel>
    """
  end

  attr :base, :string, required: true
  attr :starters, :list, required: true

  defp no_collections(assigns) do
    ~H"""
    <div class="mx-auto max-w-3xl py-10" data-role="knowledge-empty">
      <h2 class="text-2xl font-semibold tracking-tight">Answers that come from your documents</h2>
      <p class="mt-2 max-w-xl text-sm text-muted-foreground">
        Put files, pages and texts together. Chats and flows search in them, and each answer says
        which document it used. What are yours about?
      </p>
      <div class="mt-8 grid gap-3 sm:grid-cols-2">
        <.link_tile
          :for={starter <- @starters}
          navigate={"#{@base}/new?from=#{starter.id}"}
          title={starter.name}
          description={starter.about}
        >
          <:media>
            <.icon_badge icon={starter.icon} color={starter.color} size="md" />
          </:media>
        </.link_tile>
      </div>
      <.link navigate={"#{@base}/new"} class="link-primary mt-5 inline-block">
        Something else
      </.link>
    </div>
    """
  end

  defp load(socket) do
    project_id = socket.assigns.current_scope.project.id

    assign(socket,
      collections: Knowledge.list(project_id),
      counts: Knowledge.counts(project_id)
    )
  end
end
