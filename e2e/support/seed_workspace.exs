Logger.configure(level: :warning)

samples? = System.get_env("E2E_SAMPLES") == "true"

if samples? do
  # The samples start flows. The server runs them, not this script
  oban = Application.fetch_env!(:blackboex, Oban)
  Application.put_env(:blackboex, Oban, Keyword.merge(oban, queues: false, plugins: false))
  {:ok, _apps} = Application.ensure_all_started(:blackboex)
else
  Application.ensure_all_started(:ecto_sql)
  {:ok, _pid} = Blackboex.Repo.start_link()
end

alias Blackboex.{Accounts, Organizations, Projects, Repo, Settings}

email = System.fetch_env!("E2E_USER_EMAIL")
password = System.fetch_env!("E2E_USER_PASSWORD")
org_name = System.fetch_env!("E2E_ORG_NAME")
project_name = System.fetch_env!("E2E_PROJECT_NAME")

# Other tests can seed at the same time
now = DateTime.utc_now()
setup = %{id: 1, setup_completed_at: now, inserted_at: now, updated_at: now}
Repo.insert_all(Settings.InstanceSetting, [setup], on_conflict: :nothing)

{:ok, user} = Accounts.register_user(%{email: email}, materialize: samples?)
{:ok, {user, _expired_tokens}} = Accounts.update_user_password(user, %{password: password})

org = user |> Organizations.list_user_organizations() |> List.first()
{:ok, org} = Organizations.update_organization(org, %{name: org_name})

project = Projects.get_default_project(org.id)
{:ok, project} = Projects.update_project(project, %{name: project_name})

project_payload = %{
  key: "default",
  id: project.id,
  name: project.name,
  slug: project.slug,
  description: project.description,
  pages: [],
  playgrounds: [],
  flows: [],
  envVars: []
}

IO.puts(
  Jason.encode!(%{
    email: email,
    password: password,
    org: %{id: org.id, name: org.name, slug: org.slug},
    project: project_payload
  })
)
