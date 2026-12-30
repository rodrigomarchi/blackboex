defmodule Blackboex.Knowledge.Indexer do
  @moduledoc """
  Reads a document and prepares it for the search.

  The search by words works as soon as the pieces are saved. Their meaning comes from the provider
  after it, some pieces at a time, so what was done is not done again when the provider fails.
  """

  alias Blackboex.Files
  alias Blackboex.Knowledge.Collection
  alias Blackboex.Knowledge.Document
  alias Blackboex.Knowledge.Events
  alias Blackboex.Knowledge.KnowledgeQueries
  alias Blackboex.Knowledge.Piece
  alias Blackboex.Knowledge.Reader
  alias Blackboex.Knowledge.Search
  alias Blackboex.Knowledge.Splitter
  alias Blackboex.LLM.SpendingLimitError
  alias Blackboex.Repo

  # Pieces in one call to the provider
  @batch 64
  @max_pieces 10_000

  @doc """
  Reads a document. `{:error, reason}` is a problem of the provider that can pass, and `reason` is
  for people. Everything else is in the document.
  """
  @spec index(Ecto.UUID.t()) :: :ok | {:error, String.t()}
  def index(id) do
    case Document |> Repo.get(id) |> Repo.preload([:collection, :file, :page]) do
      nil -> :ok
      document -> read(document)
    end
  end

  @doc "Says that a document could not be read."
  @spec fail(Ecto.UUID.t(), String.t()) :: :ok
  def fail(id, reason), do: finish(id, status: "failed", error: reason)

  @doc "Says why a document is still waiting."
  @spec delay(Ecto.UUID.t(), String.t()) :: :ok
  def delay(id, reason), do: finish(id, error: reason)

  defp read(document) do
    with {:ok, parts} <- parts(document),
         pieces = Splitter.split(parts),
         true <- length(pieces) <= @max_pieces || {:error, "It is too large to read."} do
      write(document, pieces)
      give_meaning(document)
    else
      {:error, reason} -> fail(document.id, reason)
    end
  end

  # ── Text ─────────────────────────────────────────────────────

  defp parts(%{file: %{} = file}) do
    if Reader.reads?(file.content_type) do
      with {:ok, data} <- Files.read(file), do: Reader.read(file.content_type, data)
    else
      {:error, "Only PDF, Word (.docx), HTML and text files can be read."}
    end
  end

  defp parts(%{page: %{} = page}), do: text(page.content)
  defp parts(%{text: text}), do: text(text)

  defp text(text) do
    if String.trim(text || "") == "",
      do: {:error, "There is no text in it."},
      else: Reader.read("text/markdown", text)
  end

  # ── Pieces ───────────────────────────────────────────────────

  # A page is saved often, and most of the times nothing changes for the search
  defp write(document, pieces) do
    hash = :crypto.hash(:sha256, :erlang.term_to_binary({document.name, pieces}))

    {:ok, _done} =
      Repo.transact(fn ->
        case Repo.one(KnowledgeQueries.locked(document.id)) do
          %{content_hash: saved} when saved != hash -> replace(document, pieces, hash)
          _same_or_gone -> {:ok, :same}
        end
      end)
  end

  defp replace(document, pieces, hash) do
    document.id |> KnowledgeQueries.pieces() |> Ecto.Query.exclude(:order_by) |> Repo.delete_all()

    pieces
    |> Enum.with_index(fn piece, position ->
      Map.merge(piece, %{
        id: Ecto.UUID.generate(),
        position: position,
        document_id: document.id,
        collection_id: document.collection_id
      })
    end)
    |> Enum.chunk_every(1_000)
    |> Enum.each(&Repo.insert_all(Piece, &1))

    document.id
    |> KnowledgeQueries.pieces()
    |> KnowledgeQueries.write_words()
    |> Repo.update_all([])

    document.id
    |> KnowledgeQueries.locked()
    |> Ecto.Query.exclude(:lock)
    |> Repo.update_all(set: [content_hash: hash, pieces_count: length(pieces)])

    {:ok, :new}
  end

  # ── Meaning ──────────────────────────────────────────────────

  defp give_meaning(%{collection: collection} = document) do
    pieces =
      if Collection.by_meaning?(collection),
        do: document.id |> KnowledgeQueries.without_meaning(@batch) |> Repo.all(),
        else: []

    if pieces == [],
      do: finish(document.id, status: "ready", error: nil),
      else: with(:ok <- embed(collection, document, pieces), do: give_meaning(document))
  end

  defp embed(collection, document, pieces) do
    texts = Enum.map(pieces, &Enum.join([document.name, &1.heading, &1.text], "\n"))

    case Search.embed(collection, texts, "knowledge_index") do
      {:ok, meanings} when length(meanings) == length(pieces) ->
        for {piece, {vector, bits}} <- Enum.zip(pieces, meanings),
            do:
              piece
              |> Ecto.Changeset.change(vector: vector, bits: bits)
              |> Repo.update!(allow_stale: true)

        :ok

      {:ok, _others} ->
        {:error, "The AI provider did not answer about all the text."}

      {:error, reason} ->
        {:error, reason(reason)}
    end
  end

  defp reason(%SpendingLimitError{message: message}), do: message
  defp reason(:not_configured), do: "The integration of this collection no longer exists."

  defp reason(reason) when reason in [:invalid_api_key, :missing_api_key],
    do: "The AI provider refused the key of the integration."

  defp reason(:rate_limited), do: "The AI provider received too many requests."

  defp reason(%{status: status}) when is_integer(status) and status in 400..499,
    do:
      "The AI provider refused the request (HTTP #{status}). Check the model of this collection."

  defp reason(_other), do: "The AI provider is not available."

  # ── Status ───────────────────────────────────────────────────

  defp finish(id, changes) do
    case Repo.get(Document, id) do
      nil ->
        :ok

      document ->
        document
        |> Ecto.Changeset.change(changes)
        |> Repo.update!(allow_stale: true)
        |> Events.changed()
    end
  end
end
