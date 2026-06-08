defmodule Blackboex.Apis.ApiEditProposal do
  @moduledoc """
  Durable review proposal for API agent edit output.

  Pending proposals hold generated files and metadata without changing the
  live API file system. Accepting a proposal is the durable apply point.
  """

  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  @valid_statuses ~w(pending accepted rejected superseded)

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "api_edit_proposals" do
    field :status, :string, default: "pending"
    field :files, {:array, :map}, default: []
    field :api_attrs, :map, default: %{}
    field :summary, :string
    field :validation_metadata, :map, default: %{}
    field :resolved_at, :utc_datetime_usec

    belongs_to :api, Blackboex.Apis.Api
    belongs_to :organization, Blackboex.Organizations.Organization
    belongs_to :project, Blackboex.Projects.Project
    belongs_to :run, Blackboex.AgentConversations.AgentRun
    belongs_to :created_by, Blackboex.Accounts.User, type: :id
    belongs_to :resolved_by, Blackboex.Accounts.User, type: :id

    timestamps()
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(proposal, attrs) do
    proposal
    |> cast(attrs, [
      :api_id,
      :organization_id,
      :project_id,
      :run_id,
      :created_by_id,
      :status,
      :files,
      :api_attrs,
      :summary,
      :validation_metadata
    ])
    |> validate_required([
      :api_id,
      :organization_id,
      :project_id,
      :run_id,
      :created_by_id,
      :status,
      :files
    ])
    |> validate_inclusion(:status, @valid_statuses)
    |> validate_files()
    |> foreign_key_constraint(:api_id)
    |> foreign_key_constraint(:organization_id)
    |> foreign_key_constraint(:project_id)
    |> foreign_key_constraint(:run_id)
    |> foreign_key_constraint(:created_by_id)
    |> unique_constraint(:run_id)
  end

  @spec resolve_changeset(t(), String.t(), integer() | nil) :: Ecto.Changeset.t()
  def resolve_changeset(proposal, status, resolved_by_id) do
    proposal
    |> cast(
      %{
        status: status,
        resolved_by_id: resolved_by_id,
        resolved_at: DateTime.utc_now()
      },
      [:status, :resolved_by_id, :resolved_at]
    )
    |> validate_required([:status, :resolved_at])
    |> validate_inclusion(:status, @valid_statuses)
    |> foreign_key_constraint(:resolved_by_id)
  end

  @spec valid_statuses() :: [String.t()]
  def valid_statuses, do: @valid_statuses

  defp validate_files(changeset) do
    validate_change(changeset, :files, fn :files, files ->
      cond do
        not is_list(files) ->
          [files: "must be a list"]

        files == [] ->
          [files: "can't be blank"]

        true ->
          validate_file_entries(files)
      end
    end)
  end

  defp validate_file_entries(files) do
    if Enum.all?(files, &valid_file_entry?/1) do
      []
    else
      [files: "must include path and content for every file"]
    end
  end

  defp valid_file_entry?(file) when is_map(file) do
    path = file[:path] || file["path"]
    is_binary(path) and (Map.has_key?(file, :content) or Map.has_key?(file, "content"))
  end

  defp valid_file_entry?(_file), do: false
end
