defmodule Blackboex.ProjectEnvVars.ProjectEnvVarQueries do
  @moduledoc """
  Composable query builders for the ProjectEnvVar schema.

  All functions return `Ecto.Query.t()` values — no `Repo` calls, no side
  effects. Callers in the sub-contexts are responsible for execution.
  """

  import Ecto.Query, warn: false

  alias Blackboex.ProjectEnvVars.ProjectEnvVar

  @doc "Env vars of a project, ordered by name."
  @spec list_for_project(Ecto.UUID.t()) :: Ecto.Query.t()
  def list_for_project(project_id) do
    ProjectEnvVar
    |> where([v], v.project_id == ^project_id)
    |> order_by([v], asc: v.name)
  end

  @doc "Single env var by project and name."
  @spec by_project_and_name(Ecto.UUID.t(), String.t()) :: Ecto.Query.t()
  def by_project_and_name(project_id, name) do
    where(ProjectEnvVar, [v], v.project_id == ^project_id and v.name == ^name)
  end
end
