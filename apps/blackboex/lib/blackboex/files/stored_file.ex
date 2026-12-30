defmodule Blackboex.Files.StoredFile do
  @moduledoc """
  A file of a project. The content is apart (`Blackboex.Files.Content`), and this is all the
  rest: what it is, where it came from, and the address to share it, when it has one.

  `kept` is for the ones that a person wants to keep, also when nothing uses them.
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}

  @sources ~w(person form chat webhook flow)

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "files" do
    field :name, :string
    field :content_type, :string
    field :size, :integer
    field :source, :string
    field :kept, :boolean, default: false
    field :link_token, :string, redact: true
    field :link_expires_at, :utc_datetime_usec
    field :upload, :any, virtual: true

    belongs_to :project, Blackboex.Projects.Project
    belongs_to :created_by, Blackboex.Accounts.User, type: :id

    timestamps(type: :utc_datetime_usec)
  end

  @doc "Where a file can come from."
  @spec sources() :: [String.t()]
  def sources, do: @sources
end
