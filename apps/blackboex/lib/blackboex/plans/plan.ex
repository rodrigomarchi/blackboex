defmodule Blackboex.Plans.Plan do
  @moduledoc """
  A reviewable plan produced by an individual artifact agent before it
  implements.

  Plans are polymorphic over artifact subject:

    * `:api`
    * `:flow`
    * `:page`
    * `:playground`

  `subject_id` is a STORED generated column
  (`COALESCE(api_id, flow_id, page_id, playground_id)`) and is never cast.

  Lifecycle:

      draft -> approved -> running -> done | failed

  The DB enforces at most one active plan per artifact subject via a partial
  unique index on `(subject_type, subject_id) WHERE status IN
  ('approved','running')`.
  """

  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  @valid_statuses ~w(draft approved running done failed)
  @subject_types [:api, :flow, :page, :playground]

  @max_title_chars 200
  @max_user_message_chars 10_000
  @max_markdown_body_bytes 1_048_576
  @max_failure_reason_bytes 65_536

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "plans" do
    field :subject_type, Ecto.Enum, values: @subject_types
    field :subject_id, Ecto.UUID, read_after_writes: true

    field :status, :string, default: "draft"
    field :title, :string
    field :user_message, :string
    field :markdown_body, :string
    field :approved_at, :utc_datetime_usec
    field :failure_reason, :string

    belongs_to :project, Blackboex.Projects.Project
    belongs_to :api, Blackboex.Apis.Api
    belongs_to :flow, Blackboex.Flows.Flow
    belongs_to :page, Blackboex.Pages.Page
    belongs_to :playground, Blackboex.Playgrounds.Playground
    belongs_to :run, Blackboex.AgentConversations.AgentRun

    belongs_to :approved_by_user, Blackboex.Accounts.User,
      foreign_key: :approved_by_user_id,
      type: :id

    has_many :tasks, Blackboex.Plans.PlanTask, foreign_key: :plan_id

    timestamps(type: :utc_datetime_usec)
  end

  @subject_fk %{
    api: :api_id,
    flow: :flow_id,
    page: :page_id,
    playground: :playground_id
  }

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(plan, attrs) do
    plan
    |> cast(attrs, [
      :subject_type,
      :project_id,
      :api_id,
      :flow_id,
      :page_id,
      :playground_id,
      :run_id,
      :status,
      :title,
      :user_message,
      :markdown_body,
      :approved_by_user_id,
      :approved_at,
      :failure_reason
    ])
    |> validate_required([
      :subject_type,
      :project_id,
      :status,
      :title,
      :user_message,
      :markdown_body
    ])
    |> validate_inclusion(:status, @valid_statuses)
    |> validate_subject()
    |> validate_length(:title, max: @max_title_chars)
    |> validate_length(:user_message, max: @max_user_message_chars)
    |> validate_length(:markdown_body, max: @max_markdown_body_bytes)
    |> validate_length(:failure_reason, max: @max_failure_reason_bytes)
    |> unique_constraint(:subject_id, name: :plans_one_active_per_subject_idx)
    |> check_constraint(:subject_type, name: :plans_subject_match)
    |> foreign_key_constraint(:project_id)
    |> foreign_key_constraint(:api_id)
    |> foreign_key_constraint(:flow_id)
    |> foreign_key_constraint(:page_id)
    |> foreign_key_constraint(:playground_id)
    |> foreign_key_constraint(:run_id)
    |> foreign_key_constraint(:approved_by_user_id)
  end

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

  @spec status_changeset(t(), map()) :: Ecto.Changeset.t()
  def status_changeset(plan, attrs) do
    plan
    |> cast(attrs, [:status, :failure_reason, :approved_by_user_id, :approved_at, :run_id])
    |> validate_required([:status])
    |> validate_inclusion(:status, @valid_statuses)
    |> validate_length(:failure_reason, max: @max_failure_reason_bytes)
    |> unique_constraint(:subject_id, name: :plans_one_active_per_subject_idx)
  end

  @spec valid_statuses() :: [String.t()]
  def valid_statuses, do: @valid_statuses

  @spec subject_types() :: [atom()]
  def subject_types, do: @subject_types

  @spec admin_changeset(t(), map(), map()) :: Ecto.Changeset.t()
  def admin_changeset(struct, attrs, _metadata), do: changeset(struct, attrs)
end
