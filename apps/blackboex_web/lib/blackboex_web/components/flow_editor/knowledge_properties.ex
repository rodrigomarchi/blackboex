defmodule BlackboexWeb.Components.FlowEditor.KnowledgeProperties do
  @moduledoc "Which documents a node searches, and what it asks. Event: `update_node_data`."
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Button
  import BlackboexWeb.Components.FlowEditor.StartHint
  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.InlineCode
  import BlackboexWeb.Components.UI.FieldLabel
  import BlackboexWeb.Components.UI.InlineSelect
  import BlackboexWeb.Components.UI.InlineTextarea

  attr :data, :map, required: true
  attr :collections, :list, required: true
  attr :knowledge_path, :string, required: true

  @spec knowledge_properties(map()) :: Phoenix.LiveView.Rendered.t()
  def knowledge_properties(%{collections: []} = assigns) do
    ~H"""
    <div class="rounded-lg border border-dashed p-6 text-center">
      <.icon name="hero-book-open" class="mx-auto size-8 text-accent-amber" />
      <p class="mt-2 text-sm font-medium">This project has no documents yet</p>
      <p class="mt-1 text-muted-caption">Put some together, and flows can search in them.</p>
      <.button
        variant="outline"
        size="sm"
        class="mt-4"
        href={"#{@knowledge_path}/new"}
        target="_blank"
      >
        <.icon name="hero-plus" class="size-4" /> New collection
      </.button>
    </div>
    """
  end

  def knowledge_properties(assigns) do
    collection = Enum.find(assigns.collections, &(&1.id == assigns.data["collection_id"]))
    assigns = assign(assigns, :collection, collection)

    ~H"""
    <div class="space-y-5">
      <form id="flow-prop-form-collection_id" phx-change="update_node_data">
        <.field_label icon="hero-book-open" icon_color="text-accent-amber">Documents</.field_label>
        <div class="flex items-center gap-2">
          <.inline_select
            name="collection_id"
            value={@collection && @collection.id}
            options={
              if(@collection, do: [], else: [{"Choose a collection", ""}]) ++
                Enum.map(@collections, &{&1.name, &1.id})
            }
            data-testid="flow-prop-collection_id"
          />
          <.button
            :if={@collection}
            variant="ghost-muted"
            size="icon-sm"
            href={"#{@knowledge_path}/#{@collection.id}"}
            target="_blank"
            title="Open the documents"
            aria-label="Open the documents"
          >
            <.icon name="hero-arrow-top-right-on-square" class="size-4" />
          </.button>
        </div>
      </form>

      <form id="flow-prop-form-query" phx-change="update_node_data">
        <.field_label icon="hero-magnifying-glass" icon_color="text-accent-sky">
          Question
        </.field_label>
        <.inline_textarea
          name="query"
          value={@data["query"] || ""}
          rows="3"
          placeholder="{{input.question}}"
          phx-debounce="400"
          data-testid="flow-prop-query"
        />
      </form>
      <.hint icon="hero-arrow-down-on-square-mini">
        A text, or data of the flow, such as <.inline_code>{"{{input.question}}"}</.inline_code>.
      </.hint>
      <.start_hint />
      <.hint>
        The next step receives the pieces that answer it, the best one first. Each one has <.inline_code>text</.inline_code>,
        <.inline_code>document</.inline_code>
        and <.inline_code>source</.inline_code>.
      </.hint>
    </div>
    """
  end
end
