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

  @doc """
  Returns the decrypted plaintext value for a env var by name.

  **Do not expose the return value to end users** — intended for the
  execution engines (API sandbox, Flow runtime, Playground eval).
  """
  @spec get_env_value(Ecto.UUID.t(), String.t()) ::
          {:ok, String.t()} | {:error, :not_found}
  def get_env_value(project_id, name) do
    case get_env_var(project_id, name) do
      nil -> {:error, :not_found}
      env_var -> {:ok, env_var.encrypted_value}
    end
  end

  @doc "Creates an env var."
  @spec create(map()) :: {:ok, ProjectEnvVar.t()} | {:error, Ecto.Changeset.t()}
  def create(attrs) do
    case %ProjectEnvVar{} |> ProjectEnvVar.changeset(attrs) |> Repo.insert() do
      {:ok, env_var} = ok ->
        Audit.log_async("project_env_var.created", %{
          resource_type: "project_env_var",
          resource_id: env_var.id,
          organization_id: env_var.organization_id,
          project_id: env_var.project_id,
          metadata: %{name: env_var.name}
        })

        ok

      {:error, _changeset} = error ->
        error
    end
  end

  @doc "Updates an env var."
  @spec update(ProjectEnvVar.t(), map()) ::
          {:ok, ProjectEnvVar.t()} | {:error, Ecto.Changeset.t()}
  def update(%ProjectEnvVar{} = env_var, attrs) do
    case env_var |> ProjectEnvVar.changeset(attrs) |> Repo.update() do
      {:ok, updated} = ok ->
        Audit.log_async("project_env_var.updated", %{
          resource_type: "project_env_var",
          resource_id: updated.id,
          organization_id: updated.organization_id,
          project_id: updated.project_id,
          metadata: %{name: updated.name}
        })

        ok

      {:error, _changeset} = error ->
        error
    end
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
    case Repo.delete(env_var) do
      {:ok, deleted} = ok ->
        Audit.log_async("project_env_var.deleted", %{
          resource_type: "project_env_var",
          resource_id: deleted.id,
          organization_id: deleted.organization_id,
          project_id: deleted.project_id,
          metadata: %{name: deleted.name}
        })

        ok

      {:error, _changeset} = error ->
        error
    end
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
