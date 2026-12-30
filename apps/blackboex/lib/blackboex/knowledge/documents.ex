defmodule Blackboex.Knowledge.Documents do
  @moduledoc "The documents of a collection: files, pages of the project and texts."

  alias Blackboex.Files
  alias Blackboex.Files.StoredFile
  alias Blackboex.Knowledge.Collection
  alias Blackboex.Knowledge.Document
  alias Blackboex.Knowledge.Events
  alias Blackboex.Knowledge.KnowledgeQueries
  alias Blackboex.Knowledge.Piece
  alias Blackboex.Knowledge.Reader
  alias Blackboex.Pages.Page
  alias Blackboex.Repo
  alias Blackboex.Workers.KnowledgeWorker

  # A page is saved while somebody writes
  @page_delay_s 20
  @max_text 1_000_000

  @doc "By name, with their file and page."
  @spec list(Ecto.UUID.t()) :: [Document.t()]
  def list(collection_id),
    do:
      collection_id |> KnowledgeQueries.documents() |> Repo.all() |> Repo.preload([:file, :page])

  @spec get(Collection.t(), String.t()) :: Document.t() | nil
  def get(collection, id) do
    case Ecto.UUID.cast(id) do
      {:ok, id} ->
        collection.id
        |> KnowledgeQueries.document(id)
        |> Repo.one()
        |> Repo.preload([:file, :page])

      :error ->
        nil
    end
  end

  @doc "The first pieces of a document, in their order: what the search reads."
  @spec list_pieces(Document.t(), pos_integer()) :: [Piece.t()]
  def list_pieces(document, limit),
    do: document.id |> KnowledgeQueries.pieces() |> KnowledgeQueries.first(limit) |> Repo.all()

  @doc "Adds a file of the project. The same file again is read again."
  @spec add_file(Collection.t(), StoredFile.t()) :: {:ok, Document.t()} | {:error, String.t()}
  def add_file(%{project_id: id} = collection, %StoredFile{project_id: id} = file) do
    if Reader.reads?(file.content_type) do
      Repo.transact(fn ->
        document = put(collection, %{name: file.name, file_id: file.id}, :file_id)
        Files.use_in_document(document.id, file.id)
        {:ok, document}
      end)
    else
      {:error, "cannot be read: only PDF, Word (.docx), HTML and text files"}
    end
  end

  @doc "Adds a page of the project. When somebody changes the page, the document changes too."
  @spec add_page(Collection.t(), Page.t()) :: {:ok, Document.t()}
  def add_page(%{project_id: id} = collection, %Page{project_id: id} = page),
    do: {:ok, put(collection, %{name: page.title, page_id: page.id}, :page_id)}

  @spec add_text(Collection.t(), String.t(), String.t()) :: {:ok, Document.t()} | {:error, map()}
  def add_text(collection, name, text),
    do: save_text(%Document{collection_id: collection.id}, name, text)

  @doc "Changes a document that is a text. The errors are by field."
  @spec update_text(Document.t(), String.t(), String.t()) ::
          {:ok, Document.t()} | {:error, map()}
  def update_text(%Document{text: old} = document, name, text) when old != nil,
    do: save_text(document, name, text)

  @spec delete(Document.t()) :: :ok
  def delete(document) do
    {:ok, document} = Repo.delete(document, allow_stale: true)
    Events.changed(document)
  end

  @doc "Reads a document again, such as one that failed."
  @spec read_again(Document.t()) :: :ok
  def read_again(document) do
    changes = [status: "waiting", error: nil, updated_at: DateTime.utc_now()]
    document = document |> Ecto.Changeset.change(changes) |> Repo.update!(allow_stale: true)
    KnowledgeWorker.enqueue(document.id)
    Events.changed(document)
  end

  @doc "A page changed, so its documents wait for a new reading."
  @spec page_changed(Page.t()) :: :ok
  def page_changed(page) do
    for document <- page.id |> KnowledgeQueries.of_page() |> Repo.all() do
      changes = [name: page.title, status: "waiting", error: nil, updated_at: DateTime.utc_now()]

      document
      |> Ecto.Changeset.change(changes)
      |> Repo.update!(allow_stale: true)
      |> Events.changed()

      KnowledgeWorker.enqueue(document.id, in: @page_delay_s)
    end

    :ok
  end

  defp put(collection, fields, source) do
    document =
      %Document{collection_id: collection.id}
      |> Ecto.Changeset.change(fields)
      |> Repo.insert!(
        on_conflict: [set: [name: fields.name, status: "waiting", updated_at: DateTime.utc_now()]],
        conflict_target: [:collection_id, source],
        returning: true
      )

    KnowledgeWorker.enqueue(document.id)
    Events.changed(document)
    document
  end

  defp save_text(document, name, text) do
    {name, text} = {String.trim(name), String.trim(text)}

    errors =
      for {field, true, message} <- [
            {"name", name == "", "can't be blank"},
            {"name", String.length(name) > 200, "is too long"},
            {"text", text == "", "can't be blank"},
            {"text", String.length(text) > @max_text, "is too long"}
          ],
          into: %{},
          do: {field, message}

    if errors == %{} do
      changes = [name: name, text: text, status: "waiting", error: nil]
      document = document |> Ecto.Changeset.change(changes) |> Repo.insert_or_update!()
      KnowledgeWorker.enqueue(document.id)
      Events.changed(document)
      {:ok, document}
    else
      {:error, errors}
    end
  end
end
