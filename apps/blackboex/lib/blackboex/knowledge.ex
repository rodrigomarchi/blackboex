defmodule Blackboex.Knowledge do
  @moduledoc """
  The Knowledge context: documents that flows, and the AI inside them, search for an answer.

  A collection has documents: files, pages of the project and texts. Each document is divided into
  pieces, and a search gives the pieces that answer a question, with the name of their document.
  """

  alias Blackboex.Audit
  alias Blackboex.Files.StoredFile
  alias Blackboex.Knowledge.Collection
  alias Blackboex.Knowledge.Document
  alias Blackboex.Knowledge.Documents
  alias Blackboex.Knowledge.Events
  alias Blackboex.Knowledge.Indexer
  alias Blackboex.Knowledge.KnowledgeQueries
  alias Blackboex.Knowledge.Piece
  alias Blackboex.Knowledge.Prompt
  alias Blackboex.Knowledge.Reader
  alias Blackboex.Knowledge.Search
  alias Blackboex.Knowledge.Sources
  alias Blackboex.Pages.Page
  alias Blackboex.Projects.Project
  alias Blackboex.Repo
  alias Blackboex.Workers.KnowledgeWorker

  @forgotten_after_s 1_800

  # ── Collections ──────────────────────────────────────────────

  @spec list(Ecto.UUID.t()) :: [Collection.t()]
  def list(project_id), do: project_id |> KnowledgeQueries.for_project() |> Repo.all()

  @doc "How many documents of each status each collection has: `%{id => %{\"ready\" => 3}}`."
  @spec counts(Ecto.UUID.t()) :: %{Ecto.UUID.t() => %{String.t() => pos_integer()}}
  def counts(project_id) do
    for {id, status, count} <- project_id |> KnowledgeQueries.counts() |> Repo.all(),
        reduce: %{} do
      counts -> Map.update(counts, id, %{status => count}, &Map.put(&1, status, count))
    end
  end

  @doc "The documents of each of some collections that changed last, with their files."
  @spec newest_documents([Collection.t()], pos_integer()) :: %{Ecto.UUID.t() => [Document.t()]}
  def newest_documents(collections, count) do
    collections
    |> Enum.map(& &1.id)
    |> KnowledgeQueries.newest_documents(count)
    |> Repo.all()
    |> Repo.preload(:file)
    |> Enum.group_by(& &1.collection_id)
  end

  @spec get(Ecto.UUID.t(), String.t()) :: Collection.t() | nil
  def get(project_id, id) do
    case Ecto.UUID.cast(id) do
      {:ok, id} ->
        project_id |> KnowledgeQueries.for_project() |> KnowledgeQueries.by_id(id) |> Repo.one()

      :error ->
        nil
    end
  end

  @spec get_by_slug(Ecto.UUID.t(), String.t()) :: Collection.t() | nil
  def get_by_slug(project_id, slug),
    do:
      project_id |> KnowledgeQueries.for_project() |> KnowledgeQueries.by_slug(slug) |> Repo.one()

  @spec change(Collection.t(), map()) :: Ecto.Changeset.t()
  defdelegate change(collection, attrs \\ %{}), to: Collection, as: :changeset

  @spec languages() :: [String.t()]
  defdelegate languages, to: Collection

  @spec by_meaning?(Collection.t()) :: boolean()
  defdelegate by_meaning?(collection), to: Collection

  @doc "The slug comes from the name, unless the collection is a copy of one that already has it."
  @spec create(Project.t(), map()) ::
          {:ok, Collection.t()} | {:error, Ecto.Changeset.t()}
  def create(%Project{} = project, attrs) do
    %Collection{
      project_id: project.id,
      organization_id: project.organization_id,
      slug: attrs[:slug]
    }
    |> change(attrs)
    |> Repo.insert()
  end

  @doc """
  Changes a collection. Another language only writes the words again. Another provider or model
  means that nothing of the old meaning can be compared, so every document is read again.
  """
  @spec update(Collection.t(), map()) :: {:ok, Collection.t()} | {:error, Ecto.Changeset.t()}
  def update(collection, attrs) do
    changeset = change(collection, attrs)

    Repo.transact(fn ->
      with {:ok, saved} <- Repo.update(changeset) do
        write_again(saved, collection)
        {:ok, saved}
      end
    end)
  end

  defp write_again(saved, old) do
    pieces = KnowledgeQueries.pieces_of_collection(saved.id)

    if saved.language != old.language,
      do: pieces |> KnowledgeQueries.write_words() |> Repo.update_all([])

    if {saved.integration_id, saved.model} != {old.integration_id, old.model} do
      Repo.update_all(pieces, set: [vector: nil, bits: nil])
      saved.id |> list_documents() |> Enum.each(&read_again/1)
    end
  end

  @doc "Deletes the collection with its documents. Files and pages of the project stay."
  @spec delete(Collection.t()) :: {:ok, Collection.t()} | {:error, Ecto.Changeset.t()}
  def delete(collection), do: collection |> Repo.delete() |> Audit.record("collection.deleted")

  @doc "The collections, for the prompt of an agent."
  @spec describe([Collection.t()]) :: String.t()
  defdelegate describe(collections), to: Prompt

  # ── Documents ────────────────────────────────────────────────

  @doc "By name, with their file and page."
  @spec list_documents(Ecto.UUID.t()) :: [Document.t()]
  defdelegate list_documents(collection_id), to: Documents, as: :list

  @spec get_document(Collection.t(), String.t()) :: Document.t() | nil
  defdelegate get_document(collection, id), to: Documents, as: :get

  @spec kind(Document.t()) :: String.t()
  defdelegate kind(document), to: Document

  @doc "The first pieces of a document, in their order: what the search reads."
  @spec list_pieces(Document.t(), pos_integer()) :: [Piece.t()]
  defdelegate list_pieces(document, limit), to: Documents

  @doc "Whether a file of this type has a text to search."
  @spec reads?(String.t()) :: boolean()
  defdelegate reads?(type), to: Reader

  @doc "The text of a file of this type, by page. The error is for people."
  @spec read(String.t(), binary()) :: {:ok, [Reader.part()]} | {:error, String.t()}
  defdelegate read(type, data), to: Reader

  @doc "Adds a file of the project. The same file again is read again."
  @spec add_file(Collection.t(), StoredFile.t()) :: {:ok, Document.t()} | {:error, String.t()}
  defdelegate add_file(collection, file), to: Documents

  @doc "Adds a page of the project. When somebody changes the page, the document changes too."
  @spec add_page(Collection.t(), Page.t()) :: {:ok, Document.t()}
  defdelegate add_page(collection, page), to: Documents

  @spec add_text(Collection.t(), String.t(), String.t()) :: {:ok, Document.t()} | {:error, map()}
  defdelegate add_text(collection, name, text), to: Documents

  @doc "Changes a document that is a text. The errors are by field."
  @spec update_text(Document.t(), String.t(), String.t()) ::
          {:ok, Document.t()} | {:error, map()}
  defdelegate update_text(document, name, text), to: Documents

  @spec delete_document(Document.t()) :: :ok
  defdelegate delete_document(document), to: Documents, as: :delete

  @doc "Reads a document again, such as one that failed."
  @spec read_again(Document.t()) :: :ok
  defdelegate read_again(document), to: Documents

  @doc "A page changed, so its documents wait for a new reading."
  @spec page_changed(Page.t()) :: :ok
  defdelegate page_changed(page), to: Documents

  @doc "The subscriber receives `:documents_changed` when a document of the collection changes."
  @spec subscribe(Ecto.UUID.t()) :: :ok | {:error, term()}
  defdelegate subscribe(collection_id), to: Events

  # ── Index ────────────────────────────────────────────────────

  @spec index(Ecto.UUID.t()) :: :ok | {:error, String.t()}
  defdelegate index(document_id), to: Indexer

  @spec fail(Ecto.UUID.t(), String.t()) :: :ok
  defdelegate fail(document_id, reason), to: Indexer

  @spec delay(Ecto.UUID.t(), String.t()) :: :ok
  defdelegate delay(document_id, reason), to: Indexer

  @doc "Continues with the documents that a deploy or a crash interrupted."
  @spec index_forgotten() :: :ok
  def index_forgotten do
    DateTime.utc_now()
    |> DateTime.add(-@forgotten_after_s)
    |> KnowledgeQueries.forgotten()
    |> Repo.all()
    |> Enum.each(&KnowledgeWorker.enqueue/1)
  end

  # ── Search ───────────────────────────────────────────────────

  @doc """
  The pieces that answer a question, the best ones first, and which search found each one. The
  search by meaning costs something: `asked_by` is the context of the step of a flow that asks.
  """
  @spec search(Collection.t(), String.t(), pos_integer(), map()) :: [Search.hit()]
  defdelegate search(collection, question, limit, asked_by \\ %{}), to: Search

  @doc """
  A hit as a flow and a model see it. `source` is what an answer writes to say where it comes from:
  see `Blackboex.Knowledge.Sources`.
  """
  @spec hit_map(Search.hit()) :: map()
  def hit_map(%{piece: piece}) do
    %{
      "text" => piece.text,
      "section" => piece.heading,
      "page" => piece.page,
      "document" => piece.document.name,
      "document_id" => piece.document_id,
      "source" => Sources.mark(piece.id)
    }
    |> Map.reject(fn {_key, value} -> value == nil end)
  end

  @doc "The answer with a number in the place of each source, and what each number is."
  @spec cite(String.t(), [map()]) :: {String.t(), [Sources.source()]}
  defdelegate cite(answer, hits), to: Sources, as: :resolve

  @doc "The answer without its sources."
  @spec without_sources(String.t()) :: String.t()
  defdelegate without_sources(answer), to: Sources, as: :clean

  @doc "The same, for an answer that is not finished yet."
  @spec without_unfinished_sources(String.t()) :: String.t()
  defdelegate without_unfinished_sources(text), to: Sources, as: :clean_unfinished

  @doc "Whether an answer says where something comes from."
  @spec sources?(String.t()) :: boolean()
  defdelegate sources?(answer), to: Sources, as: :any?

  @doc "Every result of a search inside some data, such as the output of a step."
  @spec hits(term()) :: [map()]
  defdelegate hits(data), to: Sources
end
