defmodule Blackboex.ProjectEnvVars do
  @moduledoc """
  Project env vars: names and encrypted values that APIs, flows and playgrounds read at
  execution time. External callers use this module, not `Blackboex.ProjectEnvVars.Crud`.
  """

  alias Blackboex.ProjectEnvVars.Crud
  alias Blackboex.ProjectEnvVars.ProjectEnvVar
  alias Blackboex.ProjectEnvVars.Uses

  defdelegate list_env_vars(project_id), to: Crud
  defdelegate get_env_var(project_id, name), to: Crud
  defdelegate create(attrs), to: Crud
  defdelegate update(env_var, attrs), to: Crud
  defdelegate delete(env_var), to: Crud
  defdelegate load_runtime_map(project_id), to: Crud

  defdelegate names_in(code), to: Uses, as: :names
  defdelegate uses(project_id), to: Uses, as: :by_name

  @doc """
  Convenience `change/2` wrapper for the schema changeset — useful in
  LiveView forms that need to render errors.
  """
  @spec change(ProjectEnvVar.t(), map()) :: Ecto.Changeset.t()
  def change(%ProjectEnvVar{} = env_var, attrs \\ %{}) do
    ProjectEnvVar.changeset(env_var, attrs)
  end
end
