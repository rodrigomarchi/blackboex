Logger.configure(level: :warning)

Application.ensure_all_started(:ecto_sql)
{:ok, _pid} = Blackboex.Repo.start_link()

alias Blackboex.{Accounts, Organizations, Pages, Playgrounds, Projects, Settings}

email = System.fetch_env!("E2E_USER_EMAIL")
password = System.fetch_env!("E2E_USER_PASSWORD")
org_name = System.fetch_env!("E2E_ORG_NAME")
project_name = System.fetch_env!("E2E_PROJECT_NAME")
pages = System.get_env("E2E_PAGES", "[]") |> Jason.decode!()
playgrounds = System.get_env("E2E_PLAYGROUNDS", "[]") |> Jason.decode!()

unless Settings.setup_completed?() do
  Settings.mark_setup_completed!(%{
    app_name: "Blackboex E2E",
    public_url: "http://localhost:4003"
  })
end

{:ok, user} = Accounts.register_user(%{email: email}, materialize: false)
{:ok, {user, _expired_tokens}} = Accounts.update_user_password(user, %{password: password})

org = user |> Organizations.list_user_organizations() |> List.first()
{:ok, org} = Organizations.update_organization(org, %{name: org_name})

project = Projects.get_default_project(org.id)
{:ok, project} = Projects.update_project(project, %{name: project_name})

create_page = fn create_page, attrs, parent_id ->
  {:ok, page} =
    Pages.create_page(%{
      title: Map.fetch!(attrs, "title"),
      content: Map.get(attrs, "content", ""),
      organization_id: org.id,
      project_id: project.id,
      user_id: user.id,
      parent_id: parent_id
    })

  children =
    attrs
    |> Map.get("children", [])
    |> Enum.map(&create_page.(create_page, &1, page.id))

  %{
    id: page.id,
    title: page.title,
    slug: page.slug,
    content: page.content,
    children: children
  }
end

created_pages = Enum.map(pages, &create_page.(create_page, &1, nil))

created_playgrounds =
  Enum.map(playgrounds, fn attrs ->
    {:ok, playground} =
      Playgrounds.create_playground(%{
        name: Map.fetch!(attrs, "name"),
        description: Map.get(attrs, "description"),
        code: Map.get(attrs, "code", ""),
        organization_id: org.id,
        project_id: project.id,
        user_id: user.id
      })

    %{
      id: playground.id,
      name: playground.name,
      slug: playground.slug,
      description: playground.description,
      code: playground.code,
      lastOutput: playground.last_output
    }
  end)

IO.puts(
  Jason.encode!(%{
    email: email,
    password: password,
    org: %{id: org.id, name: org.name, slug: org.slug},
    project: %{id: project.id, name: project.name, slug: project.slug},
    pages: created_pages,
    playgrounds: created_playgrounds
  })
)
