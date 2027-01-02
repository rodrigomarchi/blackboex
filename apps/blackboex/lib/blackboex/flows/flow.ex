defmodule Blackboex.Flows.Flow do
  @moduledoc """
  Schema for Flows. Each flow belongs to an organization and a user.
  Stores the visual graph definition as JSONB.

  `ai_limit_micros` is how much its AI steps can cost in a month (`Blackboex.LLM.Spending`), inside
  the limit of the project. `nil` is no limit of its own.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Blackboex.Slug

  alias Blackboex.FlowExecutor.BlackboexFlow
  alias Blackboex.FlowExecutor.Check
  alias Blackboex.Flows.Webhook

  @type t :: %__MODULE__{}

  @valid_statuses ~w(draft active archived)

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "flows" do
    field :name, :string
    field :slug, :string
    field :description, :string
    field :status, :string, default: "draft"
    field :definition, :map, default: %{}
    field :ai_limit_micros, Blackboex.LLM.Cost
    field :sample_uuid, Ecto.UUID
    field :sample_manifest_version, :string

    field :webhook_secret, Blackboex.Encrypted.Binary,
      redact: true,
      autogenerate: {Webhook, :new_secret, []}

    belongs_to :organization, Blackboex.Organizations.Organization
    belongs_to :project, Blackboex.Projects.Project
    # The flow that runs when this one fails
    belongs_to :error_flow, __MODULE__
    belongs_to :user, Blackboex.Accounts.User, type: :id

    timestamps(type: :utc_datetime_usec)
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(flow, attrs) do
    flow
    |> cast(attrs, [
      :name,
      :slug,
      :description,
      :status,
      :definition,
      :sample_uuid,
      :sample_manifest_version,
      :organization_id,
      :project_id,
      :user_id
    ])
    |> validate_required([:name, :project_id])
    |> validate_length(:name, min: 1, max: 200)
    |> validate_length(:description, max: 10_000)
    |> Slug.put(:name, unique: true)
    |> validate_inclusion(:status, @valid_statuses)
    |> unique_constraint([:project_id, :slug])
    |> foreign_key_constraint(:project_id)
  end

  @doc """
  Update changeset for flows. Slug is immutable after creation.
  """
  @spec update_changeset(t(), map()) :: Ecto.Changeset.t()
  def update_changeset(flow, attrs) do
    flow
    |> cast(attrs, [
      :name,
      :description,
      :status,
      :definition,
      :sample_uuid,
      :sample_manifest_version
    ])
    |> validate_required([:name])
    |> validate_length(:name, min: 1, max: 200)
    |> validate_length(:description, max: 10_000)
    |> validate_inclusion(:status, @valid_statuses)
  end

  @doc """
  Changeset for moving a Flow to a different project (same org).
  Only allows `:project_id` to change.
  """
  @spec move_project_changeset(t(), map()) :: Ecto.Changeset.t()
  def move_project_changeset(flow, attrs) do
    flow
    |> cast(attrs, [:project_id])
    |> validate_required([:project_id])
    |> unique_constraint([:project_id, :slug])
  end

  @spec definition_changeset(t(), map()) :: Ecto.Changeset.t()
  def definition_changeset(flow, attrs) do
    flow
    |> cast(attrs, [:definition])
    |> validate_required([:definition])
    |> validate_definition_structure()
  end

  @spec ai_limit_changeset(t(), map()) :: Ecto.Changeset.t()
  def ai_limit_changeset(flow, attrs), do: cast(flow, attrs, [:ai_limit_micros])

  @spec webhook_secret_changeset(t(), map()) :: Ecto.Changeset.t()
  def webhook_secret_changeset(flow, attrs) do
    flow
    |> cast(attrs, [:webhook_secret])
    |> validate_required([:webhook_secret])
    |> update_change(:webhook_secret, &String.trim/1)
    |> validate_length(:webhook_secret, min: 16, max: 500)
  end

  @doc "The fields that the Start step asks for."
  @spec payload_schema(t()) :: [map()]
  def payload_schema(%{definition: definition}) do
    start = Enum.find(definition["nodes"] || [], %{}, &(&1["type"] == "start"))
    start["data"]["payload_schema"] || []
  end

  @doc "The fields of the answer of each End step. An empty list is a step that does not say them."
  @spec answer_fields(t() | %{definition: map()}) :: [[map()]]
  def answer_fields(%{definition: definition}) do
    for %{"type" => "end"} = node <- definition["nodes"] || [],
        do: end_fields(node["data"] || %{})
  end

  defp end_fields(%{"response_schema" => [_ | _] = schema}), do: schema

  defp end_fields(data),
    do: Enum.map(data["response_mapping"] || [], &%{"name" => &1["response_field"]})

  @doc "Whether who calls the flow gets its answer, or only the id of an execution that goes on."
  @spec waits_for_answer?(t()) :: boolean()
  def waits_for_answer?(%{definition: definition}) do
    start = Enum.find(definition["nodes"] || [], %{}, &(&1["type"] == "start"))
    start["data"]["execution_mode"] != "async"
  end

  defp validate_definition_structure(changeset) do
    case get_change(changeset, :definition) do
      nil ->
        changeset

      definition when definition == %{} ->
        changeset

      definition ->
        case BlackboexFlow.validate(definition) do
          :ok -> validate_runs(changeset, definition)
          {:error, reason} -> add_error(changeset, :definition, reason)
        end
    end
  end

  # What is saved in an active flow runs at once, for everybody who uses it
  defp validate_runs(%{data: %{status: "active"}} = changeset, definition) do
    case Check.run(definition) do
      :ok -> changeset
      {:error, reason} -> add_error(changeset, :definition, reason, validation: :active)
    end
  end

  defp validate_runs(changeset, _definition), do: changeset
end
