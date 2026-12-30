defmodule BlackboexWeb.KnowledgeLive.Show do
  @moduledoc """
  A collection: a search to try, its documents with their state, and a panel at the side to add
  documents, to see one, or to know how to use them.

  All of what the page shows is in its URL: `q`, the question, and `open`, which is `files`,
  `pages`, `text`, `use` or the id of a document. It changes by itself when a document is ready.
  """
  use BlackboexWeb, :live_view

  on_mount {BlackboexWeb.Hooks.ConfirmDialog, BlackboexWeb.KnowledgeLive.Helpers}

  import BlackboexWeb.Components.Badge
  import BlackboexWeb.Components.Knowledge.Documents
  import BlackboexWeb.Components.Knowledge.KnowledgeDrawers
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.Panel
  import BlackboexWeb.Components.UI.InlineInput
  import BlackboexWeb.KnowledgeLive.Helpers

  alias Blackboex.Files
  alias Blackboex.Knowledge
  alias Blackboex.Pages
  alias BlackboexWeb.FileUploads
  alias Plug.Conn.Query

  @adds ~w(files pages text)
  @max_at_once 20
  @max_hits 8
  @max_pieces 30

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    scope = socket.assigns.current_scope
    base = project_path(scope, "/knowledge")
    socket = assign(socket, base: base, collection: nil)

    {:ok,
     with_collection(socket, id, fn collection ->
       if connected?(socket), do: Knowledge.subscribe(collection.id)

       socket
       |> assign(
         page_title: collection.name,
         path: "#{base}/#{collection.id}",
         project_path: project_path(scope, ""),
         collection: collection,
         question: "",
         hits: nil,
         open: nil,
         document: nil,
         search: ""
       )
       |> load()
       |> FileUploads.allow(:files, collection.project_id,
         max: @max_at_once,
         progress: &arrived/3
       )
     end)}
  end

  @impl true
  def handle_params(_params, _uri, %{assigns: %{collection: nil}} = socket),
    do: {:noreply, socket}

  def handle_params(params, _uri, socket) do
    question = if is_binary(params["q"]), do: String.trim(params["q"]), else: ""
    view = %{path: socket.assigns.path, question: question, open: params["open"]}
    {:noreply, socket |> assign(view: view) |> ask(question) |> open(params["open"])}
  end

  @impl true
  def handle_info(:documents_changed, socket), do: {:noreply, socket |> load() |> refresh_open()}

  # ── Search ───────────────────────────────────────────────────

  # The provider can take some seconds to say the meaning of the question
  defp ask(%{assigns: %{question: question}} = socket, question), do: socket
  defp ask(socket, ""), do: socket |> cancel_async(:search) |> assign(question: "", hits: nil)

  defp ask(%{assigns: %{collection: collection}} = socket, question) do
    socket
    |> assign(question: question, hits: :searching)
    |> start_async(:search, fn -> Knowledge.search(collection, question, @max_hits) end)
  end

  @impl true
  def handle_async(:search, {:ok, hits}, socket), do: {:noreply, assign(socket, hits: hits)}

  def handle_async(:search, {:exit, {:shutdown, :cancel}}, socket), do: {:noreply, socket}

  def handle_async(:search, {:exit, _reason}, socket),
    do: {:noreply, socket |> put_flash(:error, "The search did not work.") |> assign(hits: [])}

  # ── Events ───────────────────────────────────────────────────

  @impl true
  def handle_event("ask", %{"q" => question}, socket),
    do: {:noreply, go(socket, q: question, open: nil)}

  def handle_event("close", _params, socket), do: {:noreply, go(socket, open: nil)}

  def handle_event("add_kind", %{"value" => kind}, socket) when kind in @adds,
    do: {:noreply, go(socket, open: kind)}

  def handle_event("choose_file", _params, socket), do: {:noreply, socket}

  def handle_event("cancel_file", params, socket),
    do: {:noreply, FileUploads.cancel(socket, params)}

  def handle_event("search_items", %{"search" => search}, socket),
    do: {:noreply, socket |> assign(search: search) |> load_items()}

  def handle_event("add_item", %{"id" => id}, socket) do
    %{collection: %{project_id: project_id} = collection, open: open} = socket.assigns

    result =
      case open do
        "files" ->
          with %{} = file <- Files.get(project_id, id), do: Knowledge.add_file(collection, file)

        "pages" ->
          with %{} = page <- Pages.get_page(project_id, id),
               do: Knowledge.add_page(collection, page)

        _closed ->
          nil
      end

    case result do
      {:ok, _document} -> {:noreply, socket |> load() |> load_items()}
      {:error, problem} -> {:noreply, put_flash(socket, :error, "It #{problem}.")}
      nil -> {:noreply, put_flash(socket, :error, "It no longer exists.")}
    end
  end

  def handle_event("change_text", %{"document" => params}, socket),
    do: {:noreply, assign(socket, form: text_form(params))}

  def handle_event("save_text", %{"document" => %{"name" => name, "text" => text}}, socket) do
    %{document: document, collection: collection} = socket.assigns

    result =
      if document,
        do: Knowledge.update_text(document, name, text),
        else: Knowledge.add_text(collection, name, text)

    case result do
      {:ok, saved} ->
        {:noreply, socket |> put_flash(:info, "Text saved.") |> load() |> go(open: saved.id)}

      {:error, errors} ->
        {:noreply, assign(socket, form: text_form(%{"name" => name, "text" => text}, errors))}
    end
  end

  def handle_event("read_again", _params, %{assigns: %{document: %{} = document}} = socket) do
    :ok = Knowledge.read_again(document)
    {:noreply, socket}
  end

  def handle_event("delete_document", %{"id" => id}, socket) do
    document = Knowledge.get_document(socket.assigns.collection, id)
    if document, do: :ok = Knowledge.delete_document(document)
    {:noreply, socket |> load() |> go(open: nil)}
  end

  # ── Uploads ──────────────────────────────────────────────────

  defp arrived(:files, %{done?: true} = entry, socket) do
    save = fn upload ->
      FileUploads.store_fields(socket, %{"file" => [upload]}, fn %{"file" => [file]} ->
        Knowledge.add_file(socket.assigns.collection, file)
      end)
    end

    case FileUploads.take(socket, entry, :knowledge_update, save) do
      :ok -> {:noreply, load(socket)}
      {:error, problem} -> {:noreply, put_flash(socket, :error, problem)}
    end
  end

  defp arrived(:files, _entry, socket), do: {:noreply, socket}

  # ── Render ───────────────────────────────────────────────────

  @impl true
  def render(%{collection: nil} = assigns), do: ~H""

  def render(assigns) do
    ~H"""
    <.page_header title={@collection.name} back_path={@base} back_label="All collections">
      <:badge>
        <.badge variant="secondary" size="xs">{documents_text(length(@documents))}</.badge>
      </:badge>
      <:actions>
        <.button variant="ghost-muted" size="sm" patch={page_url(@view, open: "use")}>
          <.icon name="hero-bolt" class="size-4" /> Use it
        </.button>
        <.button variant="ghost-muted" size="sm" navigate={"#{@path}/settings"}>
          <.icon name="hero-cog-6-tooth" class="size-4" /> Settings
        </.button>
        <.button
          variant="primary"
          size="sm"
          patch={page_url(@view, open: "files")}
          data-testid="document-add"
        >
          <.icon name="hero-plus" class="size-4" /> Add documents
        </.button>
      </:actions>
    </.page_header>

    <div class="flex min-h-0 flex-1">
      <div class="min-w-0 flex-1 space-y-6 overflow-y-auto p-6">
        <.empty_state
          :if={@documents == []}
          icon="hero-book-open"
          icon_class="text-accent-amber"
          title="No documents yet"
          description="Add files, pages of this project or a text. The search finds them some seconds after."
        >
          <:actions>
            <div class="flex gap-2">
              <.button variant="primary" patch={page_url(@view, open: "files")}>
                <.icon name="hero-paper-clip" class="size-4" /> Files
              </.button>
              <.button variant="outline" patch={page_url(@view, open: "pages")}>
                <.icon name="hero-document-text" class="size-4" /> Pages
              </.button>
              <.button variant="outline" patch={page_url(@view, open: "text")}>
                <.icon name="hero-pencil-square" class="size-4" /> Write a text
              </.button>
            </div>
          </:actions>
        </.empty_state>

        <form
          :if={@documents != []}
          id="try-search"
          phx-submit="ask"
          class="rounded-xl border bg-card p-5"
        >
          <label for="try-question" class="text-sm font-semibold">Try a question</label>
          <p class="text-muted-caption">This is what a chat or a flow finds in these documents.</p>
          <div class="mt-3 flex gap-2">
            <div class="relative flex-1">
              <.icon
                name="hero-magnifying-glass"
                class="absolute left-3 top-2.5 size-4 text-muted-foreground"
              />
              <.inline_input
                type="search"
                id="try-question"
                name="q"
                value={@question}
                placeholder="How long do I have to ask for a refund?"
                autocomplete="off"
                class="pl-9"
              />
            </div>
            <.button type="submit" variant="primary" disabled={@hits == :searching}>Search</.button>
          </div>
        </form>

        <.results
          :if={@hits}
          hits={@hits}
          question={@question}
          url={&page_url(@view, open: &1)}
          clear={page_url(@view, q: "")}
        />

        <section :if={@documents != [] and !@hits}>
          <.panel variant="divided" padding="none" data-role="documents">
            <.document_row
              :for={document <- @documents}
              document={document}
              patch={page_url(@view, open: document.id)}
              selected={@document != nil and @document.id == document.id}
              now={@now}
            />
          </.panel>
        </section>
      </div>

      <.add_drawer
        :if={@open in ~w(files pages text)}
        kind={@open}
        upload={@uploads.files}
        items={@items}
        search={@search}
        form={@form}
      />
      <.document_drawer
        :if={@document}
        document={@document}
        pieces={@pieces}
        form={@form}
        project_path={@project_path}
      />
      <.use_drawer :if={@open == "use"} collection={@collection} project_path={@project_path} />
    </div>

    <.confirm_dialog
      :if={@confirm}
      title={@confirm.title}
      description={@confirm.description}
      variant={@confirm.variant}
      confirm_label={@confirm.confirm_label}
      on_confirm={JS.push(@confirm.event, value: @confirm.meta)}
    />
    """
  end

  attr :hits, :any, required: true
  attr :question, :string, required: true
  attr :url, :any, required: true
  attr :clear, :string, required: true

  defp results(%{hits: :searching} = assigns) do
    ~H"""
    <p
      class="flex items-center justify-center gap-2 py-10 text-sm text-muted-foreground"
      role="status"
    >
      <.icon name="hero-arrow-path" class="size-4 motion-safe:animate-spin" /> Searching
    </p>
    """
  end

  defp results(assigns) do
    ~H"""
    <section class="space-y-3" data-role="hits">
      <div class="flex items-center justify-between">
        <h2 class="text-sm font-semibold">
          {if @hits == [], do: "Nothing answers", else: "The best answers to"} "{@question}"
        </h2>
        <.link patch={@clear} class="link-primary">Back to the documents</.link>
      </div>
      <.hint :if={@hits == []}>
        Try other words. A document that is still being read does not appear.
      </.hint>
      <.hit_card
        :for={{hit, place} <- Enum.with_index(@hits, 1)}
        hit={hit}
        place={place}
        patch={@url.(hit.piece.document_id)}
      />
    </section>
    """
  end

  # ── Data ─────────────────────────────────────────────────────

  defp load(%{assigns: %{collection: collection}} = socket),
    do:
      assign(socket, documents: Knowledge.list_documents(collection.id), now: DateTime.utc_now())

  defp open(socket, name) when name in @adds,
    do:
      socket
      |> assign(open: name, document: nil, search: "", form: text_form(%{}))
      |> load_items()

  defp open(socket, name) when name in [nil, "use"],
    do: assign(socket, open: name, document: nil)

  defp open(socket, id) do
    case Knowledge.get_document(socket.assigns.collection, id) do
      nil ->
        socket |> put_flash(:error, "This document is no longer here.") |> go(open: nil)

      document ->
        socket
        |> assign(open: id, form: text_form(%{"name" => document.name, "text" => document.text}))
        |> put_document(document)
    end
  end

  # What somebody is writing stays as it is
  defp refresh_open(%{assigns: %{document: nil}} = socket), do: socket

  defp refresh_open(%{assigns: %{document: document, collection: collection}} = socket) do
    case Knowledge.get_document(collection, document.id) do
      nil -> go(socket, open: nil)
      document -> put_document(socket, document)
    end
  end

  defp put_document(socket, document),
    do: assign(socket, document: document, pieces: Knowledge.list_pieces(document, @max_pieces))

  defp load_items(%{assigns: %{open: "files"} = assigns} = socket) do
    here = MapSet.new(assigns.documents, & &1.file_id)

    items =
      for file <- Files.list(assigns.collection.project_id, search: assigns.search),
          Knowledge.reads?(file.content_type),
          file.id not in here,
          do: %{id: file.id, name: file.name, description: Files.size_text(file.size)}

    assign(socket, items: items)
  end

  defp load_items(%{assigns: %{open: "pages"} = assigns} = socket) do
    here = MapSet.new(assigns.documents, & &1.page_id)
    pages = assigns.collection.project_id |> Pages.list_page_tree() |> flat("")
    assign(socket, items: Enum.reject(pages, &(&1.id in here)))
  end

  defp load_items(socket), do: assign(socket, items: [])

  defp flat(tree, above) do
    Enum.flat_map(tree, fn %{page: page, children: children} ->
      [%{id: page.id, name: page.title, description: above} | flat(children, page.title)]
    end)
  end

  defp text_form(params, errors \\ %{}) do
    errors = for {name, message} <- errors, do: {String.to_existing_atom(name), {message, []}}
    to_form(params, as: :document, errors: errors)
  end

  # ── URL ──────────────────────────────────────────────────────

  defp go(socket, changes), do: push_patch(socket, to: page_url(socket.assigns.view, changes))

  defp page_url(view, changes) do
    query =
      %{q: view.question, open: view.open}
      |> Map.merge(Map.new(changes))
      |> Map.reject(fn {_name, value} -> value in [nil, ""] end)

    if query == %{}, do: view.path, else: "#{view.path}?#{Query.encode(query)}"
  end
end
