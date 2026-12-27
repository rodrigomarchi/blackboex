defmodule Blackboex.ProjectEnvVarsFixtures do
  @moduledoc "Test helpers for creating ProjectEnvVar entities."

  alias Blackboex.ProjectEnvVars

  @doc """
  Creates a project env var for the given project.

  If no `project_id` / `organization_id` is provided, creates an org and uses
  its default project automatically.

  ## Options

    * `:organization_id` - owning org UUID (default: auto-created)
    * `:project_id` - owning project UUID (default: default project of the org)
    * `:name` - env var name (default: auto-generated, e.g. `"ENV_VAR_42"`)
    * `:value` - plaintext value (default: auto-generated, e.g. `"value-42"`)

  Returns the `%ProjectEnvVar{}` struct.
  """
  @spec project_env_var_fixture(map()) :: Blackboex.ProjectEnvVars.ProjectEnvVar.t()
  def project_env_var_fixture(attrs \\ %{}) do
    {org_id, project_id} = org_and_project(attrs)
    uid = :crypto.strong_rand_bytes(6) |> Base.encode16(case: :lower)

    {:ok, env_var} =
      ProjectEnvVars.create(%{
        organization_id: org_id,
        project_id: project_id,
        name: attrs[:name] || "ENV_VAR_#{uid}",
        value: attrs[:value] || "value-#{uid}"
      })

    env_var
  end

  defp org_and_project(attrs) do
    org_id =
      attrs[:organization_id] ||
        Blackboex.OrganizationsFixtures.org_fixture().id

    project_id =
      attrs[:project_id] ||
        (Blackboex.Projects.get_default_project(org_id) || %{id: nil}).id

    {org_id, project_id}
  end
end
