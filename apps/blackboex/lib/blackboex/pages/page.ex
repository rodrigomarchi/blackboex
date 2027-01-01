defmodule Blackboex.Pages.Page do
  @moduledoc """
  Schema for Pages. Each page belongs to a project and an organization.
  Stores free-form Markdown content for planning, documentation, and notes.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Blackboex.Slug

  @type t :: %__MODULE__{}

  @valid_statuses ~w(draft published)
  @max_content_length 1_048_576

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "pages" do
    field :title, :string
    field :slug, :string
    field :content, :string, default: ""
    field :status, :string, default: "draft"
    field :position, :integer, default: 0
    field :sample_uuid, Ecto.UUID
    field :sample_manifest_version, :string

    belongs_to :organization, Blackboex.Organizations.Organization
    belongs_to :project, Blackboex.Projects.Project
    belongs_to :user, Blackboex.Accounts.User, type: :id
    belongs_to :parent, __MODULE__
    has_many :children, __MODULE__, foreign_key: :parent_id

    timestamps(type: :utc_datetime_usec)
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(page, attrs) do
    page
    |> cast(attrs, [
      :title,
      :slug,
      :content,
      :status,
      :organization_id,
      :project_id,
      :user_id,
      :parent_id,
      :position,
      :sample_uuid,
      :sample_manifest_version
    ])
    |> validate_required([:title, :project_id, :organization_id, :user_id])
    |> validate_length(:title, min: 1, max: 255)
    |> validate_length(:content, max: @max_content_length)
    |> Slug.put(:title, unique: true)
    |> validate_inclusion(:status, @valid_statuses)
    |> unique_constraint([:project_id, :slug], error_key: :slug)
    |> foreign_key_constraint(:project_id)
    |> parent_constraint()
  end

  @doc """
  Update changeset for pages. Slug is immutable after creation.
  """
  @spec update_changeset(t(), map()) :: Ecto.Changeset.t()
  def update_changeset(page, attrs) do
    page
    |> cast(attrs, [
      :title,
      :content,
      :status,
      :parent_id,
      :position,
      :sample_uuid,
      :sample_manifest_version
    ])
    |> validate_required([:title])
    |> validate_length(:title, min: 1, max: 255)
    |> validate_length(:content, max: @max_content_length)
    |> validate_inclusion(:status, @valid_statuses)
    |> validate_no_self_parent()
    |> parent_constraint()
  end

  defp parent_constraint(changeset) do
    foreign_key_constraint(changeset, :parent_id,
      name: :pages_parent_id_fkey,
      message: "is not a page of this project"
    )
  end

  defp validate_no_self_parent(changeset) do
    parent_id = get_change(changeset, :parent_id)
    page_id = changeset.data.id

    if parent_id && parent_id == page_id do
      add_error(changeset, :parent_id, "a page cannot be its own parent")
    else
      changeset
    end
  end
end
