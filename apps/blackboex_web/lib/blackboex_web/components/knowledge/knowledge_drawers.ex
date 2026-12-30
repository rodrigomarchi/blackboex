defmodule BlackboexWeb.Components.Knowledge.KnowledgeDrawers do
  @moduledoc """
  The panels at the side of a collection: to add documents, to see one, and how to use them.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Button
  import BlackboexWeb.Components.FormField
  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Knowledge.Documents
  import BlackboexWeb.Components.Shared.ChoiceTiles
  import BlackboexWeb.Components.Shared.Drawer
  import BlackboexWeb.Components.Shared.FileDrop
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.HowTo
  import BlackboexWeb.Components.Shared.ItemPicker
  import BlackboexWeb.Components.Shared.LinkTile
  import BlackboexWeb.Components.UI.SectionHeading

  @color "bg-accent-amber/10 text-accent-amber"

  attr :kind, :string, required: true, doc: "`files`, `pages` or `text`"
  attr :upload, :any, required: true
  attr :items, :list, required: true, doc: "files or pages of the project that are not here"
  attr :search, :string, required: true
  attr :form, :map, required: true, doc: "of a text, with `name` and `text`"

  @doc "Events: `add_kind`, `choose_file`, `search_items`, `add_item`, `change_text`, `save_text`."
  @spec add_drawer(map()) :: Phoenix.LiveView.Rendered.t()
  def add_drawer(assigns) do
    assigns = assign(assigns, :color, @color)

    ~H"""
    <.drawer
      title="Add documents"
      icon="hero-plus"
      icon_class={@color}
      on_close="close"
      body_class="p-4 space-y-5"
      data-role="add-drawer"
    >
      <.choice_tiles
        options={[
          {"files", "Files", "hero-paper-clip"},
          {"pages", "Pages", "hero-document-text"},
          {"text", "Text", "hero-pencil-square"}
        ]}
        selected={@kind}
        event="add_kind"
        field="kind"
        label="What to add"
        cols="3"
      />

      <%!-- The browser sends the files from this form, so it stays --%>
      <form
        id="add-documents"
        phx-change="choose_file"
        phx-submit="choose_file"
        class={@kind != "files" && "hidden"}
      >
        <.file_drop upload={@upload} hint="PDF, Word, HTML, Markdown, CSV or text" />
      </form>

      <section :if={@kind != "text"} class="space-y-3">
        <.section_heading
          icon={if @kind == "files", do: "hero-folder-open", else: "hero-document-text"}
          icon_class="size-4 text-accent-sky"
        >
          {if @kind == "files", do: "Files of the project", else: "Pages of the project"}
        </.section_heading>
        <.item_picker
          id={"pick-#{@kind}"}
          items={@items}
          search={@search}
          placeholder="Search by name"
          icon={if @kind == "files", do: "hero-paper-clip", else: "hero-document-text"}
          color={if @kind == "files", do: "accent-emerald", else: "accent-sky"}
          on_search="search_items"
          on_pick="add_item"
        />
        <.hint :if={@kind == "pages"} icon="hero-arrow-path-mini">
          When somebody changes a page, the search changes too.
        </.hint>
      </section>

      <.text_form :if={@kind == "text"} form={@form} label="Add text" />
    </.drawer>
    """
  end

  attr :form, :map, required: true
  attr :label, :string, required: true

  defp text_form(assigns) do
    ~H"""
    <.form for={@form} id="text-form" phx-change="change_text" phx-submit="save_text">
      <.input field={@form[:name]} label="Title" placeholder="Refund policy" phx-debounce="300" />
      <.input
        field={@form[:text]}
        type="textarea"
        label="Text"
        rows="14"
        placeholder="Write or paste it here. Lines that start with # are titles."
        phx-debounce="300"
      />
      <.button type="submit" variant="primary" class="mt-2 w-full">{@label}</.button>
    </.form>
    """
  end

  attr :document, :map, required: true
  attr :pieces, :list, required: true, doc: "the first ones"
  attr :form, :map, required: true, doc: "when it is a text"
  attr :project_path, :string, required: true

  @doc "Events: `change_text`, `save_text`, `read_again`, and the dialog of `delete_document`."
  @spec document_drawer(map()) :: Phoenix.LiveView.Rendered.t()
  def document_drawer(assigns) do
    ~H"""
    <.drawer
      title={@document.name}
      icon={@document |> Blackboex.Knowledge.kind() |> kind_look() |> elem(0)}
      on_close="close"
      body_class="flex flex-col"
      data-role="document-drawer"
    >
      <div class="flex-1 space-y-6 p-4">
        <div class="flex items-center justify-between gap-3">
          <span class="text-sm text-muted-foreground">{kind_label(@document)}</span>
          <.document_status :if={@document.status != "failed"} document={@document} />
        </div>
        <.hint
          :if={@document.error}
          tone={if @document.status == "failed", do: "error", else: "warning"}
        >
          {@document.error}
        </.hint>

        <.link_tile
          :if={@document.file}
          navigate={"#{@project_path}/files?file=#{@document.file.id}"}
          title="Open the file"
          description={@document.file.name}
        >
          <:media><.document_picture document={@document} /></:media>
        </.link_tile>
        <.link_tile
          :if={@document.page}
          navigate={"#{@project_path}/pages/#{@document.page.slug}/edit"}
          title="Open the page"
          description="Change it there, and the search changes too"
        >
          <:media><.document_picture document={@document} /></:media>
        </.link_tile>
        <.text_form :if={@document.text} form={@form} label="Save text" />

        <section :if={@pieces != []} class="space-y-3 border-t pt-4" data-role="pieces">
          <.section_heading icon="hero-puzzle-piece" icon_class="size-4 text-accent-amber">
            What the search reads
          </.section_heading>
          <ol class="space-y-2">
            <li :for={piece <- @pieces} class="rounded-lg border bg-muted/20 p-3">
              <p
                :if={place_text(piece)}
                class="mb-1 truncate text-2xs font-medium text-muted-foreground"
              >
                {place_text(piece)}
              </p>
              <p class="line-clamp-4 whitespace-pre-line text-xs leading-relaxed" phx-no-format>{piece.text}</p>
            </li>
          </ol>
          <.hint :if={@document.pieces_count > length(@pieces)}>
            And {@document.pieces_count - length(@pieces)} more.
          </.hint>
        </section>
      </div>

      <div class="sticky bottom-0 flex items-center gap-2 border-t bg-card p-4">
        <.button
          variant="outline"
          class="flex-1"
          phx-click="read_again"
          disabled={@document.status == "waiting"}
        >
          <.icon name="hero-arrow-path" class="size-4" /> Read again
        </.button>
        <.button
          variant="ghost-muted"
          size="icon"
          phx-click="request_confirm"
          phx-value-action="delete_document"
          phx-value-id={@document.id}
          phx-value-name={@document.name}
          title="Take it out"
          aria-label="Take it out"
          class="hover:text-destructive"
        >
          <.icon name="hero-trash" class="size-4" />
        </.button>
      </div>
    </.drawer>
    """
  end

  attr :collection, :map, required: true
  attr :project_path, :string, required: true

  @doc "How a chat, an agent and a flow use the documents."
  @spec use_drawer(map()) :: Phoenix.LiveView.Rendered.t()
  def use_drawer(assigns) do
    assigns = assign(assigns, :color, @color)

    ~H"""
    <.drawer
      title={"Use #{@collection.name}"}
      icon="hero-bolt"
      icon_class={@color}
      on_close="close"
      body_class="p-4 space-y-6"
      data-role="use-drawer"
    >
      <section class="space-y-3">
        <.how_to icon="hero-chat-bubble-left-right" color="accent-violet" title="In a chat">
          Create the chat <strong>Answers from documents</strong>, and choose this collection in its
          <strong>AI</strong> step. Each answer says which documents it used.
        </.how_to>
        <.link_tile navigate={"#{@project_path}/chats/new"} title="Create a chat">
          <:media>
            <.icon name="hero-chat-bubble-left-right" class="size-4 text-accent-violet" />
          </:media>
        </.link_tile>
      </section>

      <section>
        <.how_to icon="hero-sparkles" color="accent-purple" title="With an agent">
          In an <strong>AI</strong> step, turn these documents on as a tool. The agent searches when
          it needs to, as many times as it needs.
        </.how_to>
      </section>

      <section class="space-y-3">
        <.how_to icon="hero-arrow-path" color="accent-blue" title="In a flow">
          Add the <strong>Documents</strong> step. It always searches, and the next step receives
          what it found.
        </.how_to>
        <.link_tile navigate={"#{@project_path}/flows"} title="Open the flows">
          <:media><.icon name="hero-arrow-path" class="size-4 text-accent-blue" /></:media>
        </.link_tile>
      </section>
    </.drawer>
    """
  end
end
