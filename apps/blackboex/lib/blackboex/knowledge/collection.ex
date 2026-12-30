defmodule Blackboex.Knowledge.Collection do
  @moduledoc """
  Documents that flows and their AI search together.

  `language` is the one of the documents, so that the search by words knows that "refunds" and
  "refund" are the same. With an integration and a `model`, there is also a search by meaning.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Blackboex.Slug

  @type t :: %__MODULE__{}

  # The dictionaries that come with PostgreSQL. `simple` compares the words as they are
  @languages ~w(simple arabic armenian basque catalan danish dutch english finnish french german
    greek hindi hungarian indonesian irish italian lithuanian nepali norwegian portuguese romanian
    russian serbian spanish swedish tamil turkish yiddish)

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "knowledge_collections" do
    field :name, :string
    field :slug, :string
    field :description, :string
    field :language, :string, default: "english"
    field :model, :string

    belongs_to :integration, Blackboex.LLM.Integrations.Integration
    belongs_to :organization, Blackboex.Organizations.Organization
    belongs_to :project, Blackboex.Projects.Project

    timestamps(type: :utc_datetime_usec)
  end

  @spec languages() :: [String.t()]
  def languages, do: @languages

  @doc "The project comes from the struct, never from a form."
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(collection, attrs) do
    collection
    |> cast(attrs, [:name, :description, :language, :integration_id, :model])
    |> validate_required([:name, :language, :organization_id, :project_id])
    |> validate_length(:name, max: 80)
    |> validate_length(:description, max: 1_000)
    |> validate_length(:model, max: 200)
    |> validate_inclusion(:language, @languages)
    |> need_model()
    |> Slug.put(:name)
    |> unique_constraint(:name,
      name: :knowledge_collections_project_id_slug_index,
      message: "is already the name of another collection"
    )
    |> foreign_key_constraint(:project_id)
    |> foreign_key_constraint(:integration_id)
  end

  @doc "Whether it has what a search by meaning needs."
  @spec by_meaning?(t()) :: boolean()
  def by_meaning?(%__MODULE__{integration_id: integration, model: model}),
    do: integration != nil and model not in [nil, ""]

  defp need_model(changeset) do
    if get_field(changeset, :integration_id),
      do: validate_required(changeset, [:model]),
      else: put_change(changeset, :model, nil)
  end
end
