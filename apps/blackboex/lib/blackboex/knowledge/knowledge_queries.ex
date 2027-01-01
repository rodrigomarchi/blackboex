defmodule Blackboex.Knowledge.KnowledgeQueries do
  @moduledoc "Queries of collections, their documents, and the pieces that a search reads."

  import Ecto.Query

  alias Blackboex.Knowledge.Collection
  alias Blackboex.Knowledge.Document
  alias Blackboex.Knowledge.Piece
  alias Blackboex.Tenancy

  # ── Collections ──────────────────────────────────────────────

  @spec for_project(Ecto.UUID.t()) :: Ecto.Query.t()
  def for_project(project_id),
    do: Collection |> Tenancy.scope_project(project_id) |> order_by([c], asc: c.name)

  @spec by_id(Ecto.Queryable.t(), Ecto.UUID.t()) :: Ecto.Query.t()
  def by_id(query, id), do: where(query, [c], c.id == ^id)

  @spec by_slug(Ecto.Queryable.t(), String.t()) :: Ecto.Query.t()
  def by_slug(query, slug), do: where(query, [c], c.slug == ^slug)

  @doc "How many documents of each status the collections of a project have."
  @spec counts(Ecto.UUID.t()) :: Ecto.Query.t()
  def counts(project_id) do
    from d in Document,
      join: c in Collection,
      on: c.id == d.collection_id,
      where: c.project_id == ^project_id,
      group_by: [d.collection_id, d.status],
      select: {d.collection_id, d.status, count()}
  end

  # ── Documents ────────────────────────────────────────────────

  # The text and the hash are only for who reads the document
  @spec documents(Ecto.UUID.t()) :: Ecto.Query.t()
  def documents(collection_id) do
    from d in Document,
      where: d.collection_id == ^collection_id,
      order_by: [asc: d.name, asc: d.id]
  end

  @doc "The documents of each collection that changed last, for a preview."
  @spec newest_documents([Ecto.UUID.t()], pos_integer()) :: Ecto.Query.t()
  def newest_documents(collection_ids, count) do
    documents =
      from d in Document,
        where: d.collection_id == parent_as(:collection).id,
        order_by: [desc: d.updated_at, desc: d.id],
        limit: ^count

    from c in Collection,
      as: :collection,
      where: c.id in ^collection_ids,
      inner_lateral_join: d in subquery(documents),
      on: true,
      order_by: [desc: d.updated_at, desc: d.id],
      select: d
  end

  @spec document(Ecto.UUID.t(), Ecto.UUID.t()) :: Ecto.Query.t()
  def document(collection_id, id), do: where(documents(collection_id), [d], d.id == ^id)

  @spec of_page(Ecto.UUID.t()) :: Ecto.Query.t()
  def of_page(page_id), do: from(d in Document, where: d.page_id == ^page_id)

  @doc "Documents that somebody should have read before a time."
  @spec forgotten(DateTime.t()) :: Ecto.Query.t()
  def forgotten(before),
    do: from(d in Document, where: d.status == "waiting" and d.updated_at < ^before, select: d.id)

  @spec locked(Ecto.UUID.t()) :: Ecto.Query.t()
  def locked(id), do: from(d in Document, where: d.id == ^id, lock: "FOR UPDATE")

  # ── Pieces ───────────────────────────────────────────────────

  @spec pieces(Ecto.UUID.t()) :: Ecto.Query.t()
  def pieces(document_id),
    do: from(p in Piece, where: p.document_id == ^document_id, order_by: p.position)

  @spec pieces_of_collection(Ecto.UUID.t()) :: Ecto.Query.t()
  def pieces_of_collection(collection_id),
    do: from(p in Piece, where: p.collection_id == ^collection_id)

  @spec without_meaning(Ecto.UUID.t(), pos_integer()) :: Ecto.Query.t()
  def without_meaning(document_id, limit),
    do: from(p in pieces(document_id), where: is_nil(p.vector), limit: ^limit)

  @doc """
  Writes what the search by words reads. The titles and the name of the document count more. Accents
  do not count, as in the words that people type.
  """
  @spec write_words(Ecto.Query.t()) :: Ecto.Query.t()
  def write_words(pieces) do
    from p in exclude(pieces, :order_by),
      join: d in Document,
      on: d.id == p.document_id,
      join: c in Collection,
      on: c.id == p.collection_id,
      update: [
        set: [
          words:
            fragment(
              """
              setweight(to_tsvector(?::text::regconfig, regexp_replace(normalize(?, NFD), '[\u0300-\u036f]', '', 'g')), 'A') ||
              setweight(to_tsvector(?::text::regconfig, regexp_replace(normalize(?, NFD), '[\u0300-\u036f]', '', 'g')), 'D')
              """,
              c.language,
              fragment("concat_ws(' ', ?, ?)", d.name, p.heading),
              c.language,
              p.text
            )
        ]
      ]
  end

  @doc "The pieces with some of the words, the best ones first. `words` is a `tsquery`."
  @spec by_words(Collection.t(), String.t(), pos_integer()) :: Ecto.Query.t()
  def by_words(collection, words, limit) do
    from p in pieces_of_collection(collection.id),
      join:
        q in fragment(
          "SELECT to_tsquery(?::text::regconfig, ?) AS words",
          ^collection.language,
          ^words
        ),
      on: true,
      where: fragment("? @@ ?", p.words, q.words),
      order_by: [desc: fragment("ts_rank(?, ?, 1)", p.words, q.words), asc: p.id],
      limit: ^limit,
      select: p.id
  end

  @doc "The pieces with the most bits equal to these, with their vectors."
  @spec by_meaning(Collection.t(), bitstring(), pos_integer()) :: Ecto.Query.t()
  def by_meaning(collection, bits, limit) do
    from p in pieces_of_collection(collection.id),
      where: fragment("length(?)", p.bits) == ^bit_size(bits),
      order_by: [asc: fragment("bit_count(? # ?)", p.bits, type(^bits, p.bits)), asc: p.id],
      limit: ^limit,
      select: {p.id, p.vector}
  end

  @spec found([Ecto.UUID.t()]) :: Ecto.Query.t()
  def found(ids) do
    from p in Piece,
      where: p.id in ^ids,
      join: d in assoc(p, :document),
      preload: [document: d]
  end

  @spec first(Ecto.Query.t(), pos_integer()) :: Ecto.Query.t()
  def first(query, limit), do: limit(query, ^limit)
end
