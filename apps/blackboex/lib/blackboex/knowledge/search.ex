defmodule Blackboex.Knowledge.Search do
  @moduledoc """
  Finds the pieces that answer a question.

  Two searches, and a piece that both find comes first. The one by words finds names, codes and
  numbers. The one by meaning finds the same idea in other words, and needs a provider: without
  one, or when it does not answer, the words alone still work.
  """

  alias Blackboex.Knowledge.Collection
  alias Blackboex.Knowledge.KnowledgeQueries
  alias Blackboex.Knowledge.Meaning
  alias Blackboex.Knowledge.Piece
  alias Blackboex.LLM
  alias Blackboex.LogSanitizer
  alias Blackboex.Repo

  require Logger

  # What each search brings, before they join
  @found 30
  # The bits are fast and not exact, so the vectors of more pieces decide
  @compared 200
  # How much less the next place of a list counts
  @flat 60
  @max_question 2_000
  @max_words 40

  @type hit :: %{piece: Piece.t(), by: [:words | :meaning]}

  @spec search(Collection.t(), String.t(), pos_integer(), map()) :: [hit()]
  def search(collection, question, limit, asked_by) do
    question = question |> String.slice(0, @max_question) |> String.trim()

    if question == "",
      do: [],
      else:
        [
          words: by_words(collection, question),
          meaning: by_meaning(collection, question, asked_by)
        ]
        |> join()
        |> Enum.take(limit)
        |> load()
  end

  # ── By words ─────────────────────────────────────────────────

  defp by_words(collection, question) do
    case words(question, collection.language) do
      "" -> []
      words -> collection |> KnowledgeQueries.by_words(words, @found) |> Repo.all()
    end
  end

  # Any of the words. Without a dictionary, also the longer words that start with them
  defp words(question, language) do
    ending = if language == "simple", do: ":*", else: ""

    ~r/[\p{L}\p{N}]+/u
    |> Regex.scan(question |> String.normalize(:nfd) |> String.replace(~r/\p{Mn}/u, ""))
    |> List.flatten()
    |> Enum.uniq()
    |> Enum.take(@max_words)
    |> Enum.map_join(" | ", &"'#{&1}'#{ending}")
  end

  # ── By meaning ───────────────────────────────────────────────

  defp by_meaning(collection, question, asked_by) do
    if Collection.by_meaning?(collection),
      do: closest(collection, question, asked_by),
      else: []
  end

  defp closest(collection, question, asked_by) do
    case embed(collection, [question], "knowledge_search", asked_by) do
      {:ok, [{vector, bits}]} ->
        collection
        |> KnowledgeQueries.by_meaning(bits, @compared)
        |> Repo.all()
        |> Enum.sort_by(fn {_id, other} -> -Meaning.similarity(vector, other) end)
        |> Enum.take(@found)
        |> Enum.map(&elem(&1, 0))

      {:error, reason} ->
        Logger.warning("search by meaning failed: #{LogSanitizer.sanitize(reason)}")
        []
    end
  end

  @doc "The meaning of some texts, with the provider of the collection."
  @spec embed(Collection.t(), [String.t()], String.t(), map()) ::
          {:ok, [{Meaning.vector(), bitstring()}]} | {:error, term()}
  def embed(collection, texts, operation, asked_by \\ %{}) do
    result =
      LLM.embed(texts,
        integration_id: collection.integration_id,
        model: collection.model,
        operation: operation,
        organization_id: collection.organization_id,
        project_id: collection.project_id,
        flow_id: asked_by[:flow_id],
        interface_id: asked_by[:interface_id]
      )

    with {:ok, %{vectors: vectors}} <- result, do: {:ok, Enum.map(vectors, &Meaning.encode/1)}
  end

  # ── Join ─────────────────────────────────────────────────────

  # The numbers of the two searches cannot be compared, and their places can
  defp join(lists) do
    places =
      for {by, ids} <- lists,
          {id, place} <- Enum.with_index(ids, 1),
          do: {id, by, 1 / (@flat + place)}

    places
    |> Enum.group_by(&elem(&1, 0))
    |> Enum.map(fn {id, places} ->
      %{
        id: id,
        by: Enum.map(places, &elem(&1, 1)),
        score: places |> Enum.map(&elem(&1, 2)) |> Enum.sum()
      }
    end)
    |> Enum.sort_by(&{-&1.score, &1.id})
  end

  defp load(found) do
    pieces =
      found
      |> Enum.map(& &1.id)
      |> KnowledgeQueries.found()
      |> Repo.all()
      |> Map.new(&{&1.id, &1})

    for %{id: id, by: by} <- found, piece = pieces[id], do: %{piece: piece, by: by}
  end
end
