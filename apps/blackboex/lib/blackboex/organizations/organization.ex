defmodule Blackboex.Organizations.Organization do
  @moduledoc """
  Schema for organizations. Each user belongs to at least one organization.

  `activity_days` is for how long `Blackboex.Audit` keeps its activity. `nil` keeps it all.
  """
  use Ecto.Schema

  import Ecto.Changeset

  alias Blackboex.Slug

  @type t :: %__MODULE__{}

  @activity_choices [90, 180, 365]

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "organizations" do
    field :name, :string
    field :slug, :string
    # Only `Blackboex.TwoSteps` changes it
    field :require_two_steps, :boolean, default: false
    field :activity_days, :integer, default: 365

    has_many :memberships, Blackboex.Organizations.Membership
    has_many :users, through: [:memberships, :user]
    has_many :projects, Blackboex.Projects.Project

    timestamps(type: :utc_datetime_usec)
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(organization, attrs) do
    organization
    |> cast(attrs, [:name, :slug, :activity_days])
    |> validate_required([:name])
    |> validate_length(:name, max: 100)
    |> validate_inclusion(:activity_days, @activity_choices)
    |> keep_slug()
    |> Slug.put(:name)
    |> unique_constraint(:slug)
  end

  # The slug is in the URLs that people saved, so it never changes
  defp keep_slug(%Ecto.Changeset{data: %__MODULE__{slug: slug}} = changeset)
       when is_binary(slug) and slug != "",
       do: delete_change(changeset, :slug)

  defp keep_slug(changeset), do: changeset
end
