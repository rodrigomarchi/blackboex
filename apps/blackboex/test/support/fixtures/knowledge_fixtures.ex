defmodule Blackboex.KnowledgeFixtures do
  @moduledoc "Test helpers for the collections of documents of a project."

  alias Blackboex.Knowledge
  alias Blackboex.Knowledge.Collection
  alias Blackboex.Knowledge.Document
  alias Blackboex.ProjectsFixtures

  @doc """
  Creates a collection. Options: `:project` and the fields of `Collection`. By default
  the search is only by words.
  """
  @spec collection_fixture(map()) :: Collection.t()
  def collection_fixture(attrs \\ %{}) do
    {project, attrs} = Map.pop_lazy(attrs, :project, &ProjectsFixtures.project_fixture/0)
    defaults = %{name: "Manuals #{System.unique_integer([:positive])}"}
    {:ok, collection} = Knowledge.create(project, Map.merge(defaults, attrs))
    collection
  end

  @doc "Adds a text to a collection and reads it. Options: `:name` and `:text`."
  @spec document_fixture(Collection.t(), map()) :: Document.t()
  def document_fixture(collection, attrs \\ %{}) do
    name = attrs[:name] || "Refund policy"
    text = attrs[:text] || "Refunds are possible for 30 days after the purchase."
    {:ok, document} = Knowledge.add_text(collection, name, text)
    :ok = Knowledge.index(document.id)
    Knowledge.get_document(collection, document.id)
  end

  @doc "Named setup: a collection in the project of the context."
  @spec create_collection(map()) :: map()
  def create_collection(%{project: project}),
    do: %{collection: collection_fixture(%{project: project})}
end
