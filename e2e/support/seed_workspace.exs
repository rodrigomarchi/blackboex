Logger.configure(level: :warning)

Application.ensure_all_started(:ecto_sql)
{:ok, _pid} = Blackboex.Repo.start_link()

defmodule Blackboex.E2ESeedWorkspace do
  @moduledoc false

  @spec replace_flow_refs(any(), map()) :: any()
  def replace_flow_refs(value, flow_refs) when is_map(value) do
    Map.new(value, fn {key, nested} -> {key, replace_flow_refs(nested, flow_refs)} end)
  end

  def replace_flow_refs(value, flow_refs) when is_list(value) do
    Enum.map(value, &replace_flow_refs(&1, flow_refs))
  end

  def replace_flow_refs("{{flow:" <> rest = value, flow_refs) do
    key = String.trim_trailing(rest, "}}")
    Map.get(flow_refs, key, value)
  end

  def replace_flow_refs(value, _flow_refs), do: value

  @spec webhook_path(map()) :: String.t()
  def webhook_path(flow) do
    "/webhooks/flows/#{flow.organization_id}/#{flow.project_id}/#{flow.slug}"
  end

  @spec create_flow!(map(), map(), map(), map(), map()) :: Blackboex.Flows.Flow.t()
  def create_flow!(attrs, org, project, user, flow_refs) do
    definition =
      attrs
      |> Map.get("definition")
      |> replace_flow_refs(flow_refs)

    flow_attrs =
      %{
        name: Map.fetch!(attrs, "name"),
        description: Map.get(attrs, "description"),
        organization_id: org.id,
        project_id: project.id,
        user_id: user.id
      }
      |> maybe_put_definition(definition)

    flow =
      case Map.get(attrs, "template") do
        template when is_binary(template) and template != "" ->
          {:ok, flow} = Blackboex.Flows.create_flow_from_template(flow_attrs, template)
          flow

        _ ->
          {:ok, flow} = Blackboex.Flows.create_flow(flow_attrs)
          flow
      end

    if Map.get(attrs, "activate", false) do
      {:ok, flow} = Blackboex.Flows.activate_flow(flow)
      flow
    else
      flow
    end
  end

  defp maybe_put_definition(attrs, nil), do: attrs
  defp maybe_put_definition(attrs, definition), do: Map.put(attrs, :definition, definition)
end

alias Blackboex.{Accounts, Organizations, Pages, Playgrounds, Projects, Settings}

email = System.fetch_env!("E2E_USER_EMAIL")
password = System.fetch_env!("E2E_USER_PASSWORD")
org_name = System.fetch_env!("E2E_ORG_NAME")
project_name = System.fetch_env!("E2E_PROJECT_NAME")
pages = System.get_env("E2E_PAGES", "[]") |> Jason.decode!()
playgrounds = System.get_env("E2E_PLAYGROUNDS", "[]") |> Jason.decode!()
flows = System.get_env("E2E_FLOWS", "[]") |> Jason.decode!()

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

{created_flows, _flow_refs} =
  Enum.reduce(flows, {[], %{}}, fn attrs, {created, flow_refs} ->
    flow = Blackboex.E2ESeedWorkspace.create_flow!(attrs, org, project, user, flow_refs)

    next_refs =
      case Map.get(attrs, "key") do
        key when is_binary(key) and key != "" -> Map.put(flow_refs, key, flow.id)
        _ -> flow_refs
      end

    entry = %{
      id: flow.id,
      name: flow.name,
      slug: flow.slug,
      description: flow.description,
      status: flow.status,
      webhookPath: Blackboex.E2ESeedWorkspace.webhook_path(flow)
    }

    {[entry | created], next_refs}
  end)

created_flows = Enum.reverse(created_flows)

IO.puts(
  Jason.encode!(%{
    email: email,
    password: password,
    org: %{id: org.id, name: org.name, slug: org.slug},
    project: %{id: project.id, name: project.name, slug: project.slug},
    pages: created_pages,
    playgrounds: created_playgrounds,
    flows: created_flows
  })
)
