defmodule BlackboexWeb.KnowledgeLive.Index do
  @moduledoc "The collections of documents of a project, and whether their documents are ready."
  use BlackboexWeb, :live_view

  on_mount {BlackboexWeb.Hooks.ThingList, :knowledge}
  @behaviour BlackboexWeb.Hooks.ThingList

  import BlackboexWeb.Components.DropdownMenu, only: [menu_item: 1]
  import BlackboexWeb.Components.Knowledge.Documents
  import BlackboexWeb.Components.Shared.ThingCard
  import BlackboexWeb.Components.Shared.ThingList
  import BlackboexWeb.KnowledgeLive.Helpers

  alias Blackboex.Knowledge

  @preview_documents 4

  @impl BlackboexWeb.Hooks.ThingList
  def list(:knowledge, scope), do: Knowledge.list(scope.project.id)

  @impl BlackboexWeb.Hooks.ThingList
  def details(collections, scope) do
    %{
      documents: Knowledge.newest_documents(collections, @preview_documents),
      counts: Knowledge.counts(scope.project.id)
    }
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <.thing_list list={@list}>
      <:card :let={collection}>
        <.thing_card list={@list} thing={collection} path={"#{@list.base}/#{collection.id}"}>
          <:preview>
            <.documents_picture documents={@list.details.documents[collection.id] || []} />
          </:preview>
          <:subtitle>{collection.description}</:subtitle>
          <:menu>
            <.menu_item
              :if={@list.allowed.update}
              icon="hero-cog-6-tooth-mini"
              navigate={"#{@list.base}/#{collection.id}/settings"}
            >
              Settings
            </.menu_item>
          </:menu>
          <:footer>
            <.collection_state
              counts={@list.details.counts[collection.id] || %{}}
              by_meaning={Knowledge.by_meaning?(collection)}
            />
          </:footer>
        </.thing_card>
      </:card>
    </.thing_list>
    """
  end

  attr :counts, :map, required: true
  attr :by_meaning, :boolean, required: true

  defp collection_state(assigns) do
    assigns = assign(assigns, :total, assigns.counts |> Map.values() |> Enum.sum())

    ~H"""
    <span class="tabular-nums" data-role="document-count">{documents_text(@total)}</span>
    <span :if={@counts["waiting"]} class="flex items-center gap-1.5">
      <.icon name="hero-arrow-path-mini" class="size-4 text-accent-sky motion-safe:animate-spin" />
      {@counts["waiting"]} reading
    </span>
    <span :if={@counts["failed"]} class="flex items-center gap-1.5 text-destructive">
      <.icon name="hero-exclamation-circle-mini" class="size-4" /> {@counts["failed"]} failed
    </span>
    <span class="ml-auto flex items-center gap-1.5" title="How the search finds the answers">
      <.icon
        name={if @by_meaning, do: "hero-light-bulb-mini", else: "hero-language-mini"}
        class="size-4"
      />
      {if @by_meaning, do: "By meaning", else: "By words"}
    </span>
    """
  end
end
