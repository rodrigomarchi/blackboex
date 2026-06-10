defmodule Blackboex.ArtifactProposals.ArtifactProposal do
  @moduledoc """
  Durable post-generation review proposal for a single artifact.

  Pending proposals hold generated payloads without changing the live artifact.
  The payload is typed by `subject_type`:

    * `:api` -> `%{"files" => [...], "api_attrs" => %{}}`
    * `:flow` -> `%{"definition" => %{...}}`
    * `:page` -> `%{"content" => markdown}`
    * `:playground` -> `%{"code" => code, "code_before" => previous_code}`
  """

  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  @valid_statuses ~w(pending accepted rejected superseded)
  @subject_types [:api, :flow, :page, :playground]

  @max_summary_chars 10_000
  @max_payload_bytes 1_048_576

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "artifact_proposals" do
    field :subject_type, Ecto.Enum, values: @subject_types
    field :subject_id, Ecto.UUID, read_after_writes: true

    field :status, :string, default: "pending"
    field :summary, :string
    field :payload, :map, default: %{}
    field :validation_metadata, :map, default: %{}
    field :resolved_at, :utc_datetime_usec

    belongs_to :organization, Blackboex.Organizations.Organization
    belongs_to :project, Blackboex.Projects.Project
    belongs_to :api, Blackboex.Apis.Api
    belongs_to :flow, Blackboex.Flows.Flow
    belongs_to :page, Blackboex.Pages.Page
    belongs_to :playground, Blackboex.Playgrounds.Playground
    belongs_to :run, Blackboex.AgentConversations.AgentRun

    belongs_to :created_by, Blackboex.Accounts.User,
      foreign_key: :created_by_id,
      type: :id

    belongs_to :resolved_by, Blackboex.Accounts.User,
      foreign_key: :resolved_by_id,
      type: :id

    timestamps(type: :utc_datetime_usec)
  end

  @subject_fk %{
    api: :api_id,
    flow: :flow_id,
    page: :page_id,
    playground: :playground_id
  }

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(proposal, attrs) do
    proposal
    |> cast(attrs, [
      :subject_type,
      :organization_id,
      :project_id,
      :api_id,
      :flow_id,
      :page_id,
      :playground_id,
      :run_id,
      :created_by_id,
      :status,
      :summary,
      :payload,
      :validation_metadata
    ])
    |> validate_required([
      :subject_type,
      :organization_id,
      :project_id,
      :run_id,
      :created_by_id,
      :status,
      :payload
    ])
    |> validate_inclusion(:status, @valid_statuses)
    |> validate_length(:summary, max: @max_summary_chars)
    |> validate_payload_size()
    |> validate_subject()
    |> validate_payload()
    |> unique_constraint(:run_id)
    |> check_constraint(:subject_type, name: :artifact_proposals_subject_match)
    |> check_constraint(:subject_type, name: :artifact_proposals_subject_type_check)
    |> check_constraint(:status, name: :artifact_proposals_status_check)
    |> foreign_key_constraint(:organization_id)
    |> foreign_key_constraint(:project_id)
    |> foreign_key_constraint(:api_id)
    |> foreign_key_constraint(:flow_id)
    |> foreign_key_constraint(:page_id)
    |> foreign_key_constraint(:playground_id)
    |> foreign_key_constraint(:run_id)
    |> foreign_key_constraint(:created_by_id)
  end

  @spec payload_changeset(t(), map()) :: Ecto.Changeset.t()
  def payload_changeset(proposal, payload) when is_map(payload) do
    proposal
    |> cast(%{payload: payload}, [:payload])
    |> validate_required([:payload])
    |> validate_payload_size()
    |> validate_payload()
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
    |> check_constraint(:status, name: :artifact_proposals_status_check)
    |> foreign_key_constraint(:resolved_by_id)
  end

  @spec valid_statuses() :: [String.t()]
  def valid_statuses, do: @valid_statuses

  @spec subject_types() :: [atom()]
  def subject_types, do: @subject_types

  @spec admin_changeset(t(), map(), map()) :: Ecto.Changeset.t()
  def admin_changeset(struct, attrs, _metadata), do: changeset(struct, attrs)

  defp validate_subject(changeset) do
    case get_field(changeset, :subject_type) do
      type when is_map_key(@subject_fk, type) -> require_one_artifact_fk(changeset, type)
      _ -> changeset
    end
  end

  defp require_one_artifact_fk(changeset, type) do
    expected = Map.fetch!(@subject_fk, type)
    others = @subject_fk |> Map.values() |> List.delete(expected)

    changeset
    |> validate_required([expected])
    |> require_artifact_fks_absent(others)
  end

  defp require_artifact_fks_absent(changeset, fields) do
    Enum.reduce(fields, changeset, fn field, acc ->
      if is_nil(get_field(acc, field)) do
        acc
      else
        add_error(acc, field, "must be empty for subject_type #{get_field(acc, :subject_type)}")
      end
    end)
  end

  defp validate_payload_size(changeset) do
    validate_change(changeset, :payload, fn :payload, payload ->
      case Jason.encode(payload) do
        {:ok, encoded} when byte_size(encoded) <= @max_payload_bytes -> []
        {:ok, _encoded} -> [payload: "is too large"]
        {:error, _reason} -> [payload: "must be JSON encodable"]
      end
    end)
  end

  defp validate_payload(changeset) do
    type = get_field(changeset, :subject_type)
    payload = get_field(changeset, :payload) || %{}

    case {type, payload} do
      {:api, payload} -> validate_api_payload(changeset, payload)
      {:flow, payload} -> validate_map_key(changeset, payload, "definition")
      {:page, payload} -> validate_string_key(changeset, payload, "content")
      {:playground, payload} -> validate_string_key(changeset, payload, "code")
      _ -> changeset
    end
  end

  defp validate_api_payload(changeset, payload) do
    files = payload_value(payload, "files")

    cond do
      not is_list(files) ->
        add_error(changeset, :payload, "api proposals require files")

      files == [] ->
        add_error(changeset, :payload, "api proposals require at least one file")

      Enum.all?(files, &valid_file_entry?/1) ->
        changeset

      true ->
        add_error(changeset, :payload, "api files must include path and content")
    end
  end

  defp validate_map_key(changeset, payload, key) do
    value = payload_value(payload, key)

    if is_map(value) do
      changeset
    else
      add_error(changeset, :payload, "#{key} must be a map")
    end
  end

  defp validate_string_key(changeset, payload, key) do
    value = payload_value(payload, key)

    if is_binary(value) do
      changeset
    else
      add_error(changeset, :payload, "#{key} must be a string")
    end
  end

  defp payload_value(payload, key),
    do: Map.get(payload, key) || Map.get(payload, payload_atom_key(key))

  defp payload_atom_key("api_attrs"), do: :api_attrs
  defp payload_atom_key("code_before"), do: :code_before
  defp payload_atom_key("code"), do: :code
  defp payload_atom_key("content"), do: :content
  defp payload_atom_key("definition"), do: :definition
  defp payload_atom_key("files"), do: :files
  defp payload_atom_key(_key), do: nil

  defp valid_file_entry?(file) when is_map(file) do
    path = file[:path] || file["path"]
    is_binary(path) and (Map.has_key?(file, :content) or Map.has_key?(file, "content"))
  end

  defp valid_file_entry?(_file), do: false
end
