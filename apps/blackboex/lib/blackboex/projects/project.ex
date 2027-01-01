defmodule Blackboex.Projects.Project do
  @moduledoc """
  Schema for projects. Projects group APIs, Flows, and other resources
  within an Organization.

  `history_days` is for how long `Blackboex.History` keeps what already ended. `nil` keeps it all.
  `ai_limit_micros` is how much its AI can cost in a month (`Blackboex.LLM.Spending`). `nil` is no limit.
  """
  use Ecto.Schema

  import Ecto.Changeset

  alias Blackboex.Slug

  @type t :: %__MODULE__{}

  @history_choices [30, 90, 180, 365]

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "projects" do
    field :name, :string
    field :slug, :string
    field :description, :string
    field :sample_workspace, :boolean, default: false
    field :sample_manifest_version, :string
    field :sample_synced_at, :utc_datetime_usec
    field :history_days, :integer, default: 90
    field :ai_limit_micros, Blackboex.LLM.Cost

    belongs_to :organization, Blackboex.Organizations.Organization

    has_many :project_memberships, Blackboex.Projects.ProjectMembership

    has_many :users, through: [:project_memberships, :user]

    timestamps(type: :utc_datetime_usec)
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(project, attrs) do
    project
    |> cast(attrs, [
      :name,
      :slug,
      :description,
      :sample_workspace,
      :sample_manifest_version,
      :sample_synced_at,
      :history_days,
      :ai_limit_micros,
      :organization_id
    ])
    |> validate_required([:name, :organization_id])
    |> validate_length(:name, max: 100)
    |> validate_length(:description, max: 1_000)
    |> validate_inclusion(:history_days, @history_choices)
    |> Slug.put(:name, unique: true)
    |> unique_constraint(:slug, name: :projects_organization_id_slug_index)
  end

  @doc """
  Update changeset for projects. Slug is immutable after creation.
  """
  @spec update_changeset(t(), map()) :: Ecto.Changeset.t()
  def update_changeset(project, attrs) do
    project
    |> cast(attrs, [
      :name,
      :description,
      :history_days,
      :ai_limit_micros
    ])
    |> validate_required([:name])
    |> validate_length(:name, max: 100)
    |> validate_length(:description, max: 1_000)
    |> validate_inclusion(:history_days, @history_choices)
  end

  @doc "For how many days a project can keep its history. The dashboards need the last 30."
  @spec history_choices() :: [pos_integer()]
  def history_choices, do: @history_choices
end
