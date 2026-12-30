defmodule Blackboex.ProjectEnvVars.Crud do
  @moduledoc "CRUD operations for project env vars. All reads are scoped to one project."

  alias Blackboex.Audit
  alias Blackboex.ProjectEnvVars.ProjectEnvVar
  alias Blackboex.ProjectEnvVars.ProjectEnvVarQueries
  alias Blackboex.Repo

  @doc "Lists the env vars for a project, ordered by name."
  @spec list_env_vars(Ecto.UUID.t()) :: [ProjectEnvVar.t()]
  def list_env_vars(project_id) do
    project_id |> ProjectEnvVarQueries.list_for_project() |> Repo.all()
  end

  @doc "Fetches a single env var by project + name. Returns `nil` when not found."
  @spec get_env_var(Ecto.UUID.t(), String.t()) :: ProjectEnvVar.t() | nil
  def get_env_var(project_id, name) do
    project_id |> ProjectEnvVarQueries.by_project_and_name(name) |> Repo.one()
  end

  @doc "Creates an env var."
  @spec create(map()) :: {:ok, ProjectEnvVar.t()} | {:error, Ecto.Changeset.t()}
  def create(attrs) do
    %ProjectEnvVar{}
    |> ProjectEnvVar.changeset(attrs)
    |> Repo.insert()
    |> Audit.record("env_var.created")
  end

  @doc "Updates an env var."
  @spec update(ProjectEnvVar.t(), map()) ::
          {:ok, ProjectEnvVar.t()} | {:error, Ecto.Changeset.t()}
  def update(%ProjectEnvVar{} = env_var, attrs) do
    env_var |> ProjectEnvVar.changeset(attrs) |> Repo.update() |> Audit.record("env_var.updated")
  end

  @doc """
  Deletes an env var.

  Returns `{:ok, struct}` on success, `{:error, changeset}` on constraint
  failure, or `{:error, :stale}` when the row no longer exists in the
  database (already deleted by another process).
  """
  @spec delete(ProjectEnvVar.t()) ::
          {:ok, ProjectEnvVar.t()} | {:error, Ecto.Changeset.t()} | {:error, :stale}
  def delete(%ProjectEnvVar{} = env_var) do
    env_var |> Repo.delete() |> Audit.record("env_var.deleted")
  rescue
    Ecto.StaleEntryError -> {:error, :stale}
  end

  @doc """
  Loads all env vars for a project as a plaintext map
  `%{name => value}` in a single query.

  Returns `%{}` when the project has no env vars or the project_id is unknown.
  """
  @spec load_runtime_map(Ecto.UUID.t()) :: %{optional(String.t()) => String.t()}
  def load_runtime_map(project_id) do
    project_id
    |> ProjectEnvVarQueries.list_for_project()
    |> Repo.all()
    |> Map.new(fn env_var -> {env_var.name, env_var.encrypted_value} end)
  end
end
