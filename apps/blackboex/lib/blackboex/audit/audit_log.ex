defmodule Blackboex.Audit.AuditLog do
  @moduledoc """
  One thing that somebody did. Nobody changes it later. `name` and `detail` are written at that
  time, because the thing can get another name or go away. Without a `user`, the server did it, or a person
  without an account when there is an `ip_address`.
  """
  use Blackboex.Schema

  alias Blackboex.Accounts.User
  alias Blackboex.Organizations.Organization
  alias Blackboex.Projects.Project

  @type t :: %__MODULE__{}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "audit_logs" do
    field :action, :string
    field :thing_id, :string
    field :name, :string
    field :detail, :string
    field :ip_address, :string

    belongs_to :user, User, type: :id
    belongs_to :organization, Organization
    # Not a foreign key: this stays after the project goes away
    belongs_to :project, Project

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end
end
