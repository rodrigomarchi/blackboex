defmodule Blackboex.Samples.Workspace do
  @moduledoc """
  Creates and updates the project of samples that each organization gets.

  A sync brings the samples of this version. What a person changed since the last one stays as it
  is, except the pages of the guide: they are the documentation, and always follow the product.
  """

  import Ecto.Query, warn: false

  alias Blackboex.Apis
  alias Blackboex.Apis.{Api, Files}
  alias Blackboex.Audit
  alias Blackboex.Flows
  alias Blackboex.Flows.Flow
  alias Blackboex.Interfaces
  alias Blackboex.Organizations.Membership
  alias Blackboex.Pages.Page
  alias Blackboex.Playgrounds
  alias Blackboex.Playgrounds.Playground
  alias Blackboex.Projects.{Project, ProjectMembership}
  alias Blackboex.Repo
  alias Blackboex.Samples.Activity
  alias Blackboex.Samples.Guide
  alias Blackboex.Samples.Manifest

  require Logger

  @sample_project_name "Examples"

  @type sync_result :: %{
          project: Project.t(),
          apis: non_neg_integer(),
          flows: non_neg_integer(),
          forms: non_neg_integer(),
          chats: non_neg_integer(),
          pages: non_neg_integer(),
          playgrounds: non_neg_integer()
        }

  @spec provision_for_org(
          Blackboex.Organizations.Organization.t(),
          Blackboex.Accounts.User.t(),
          keyword()
        ) ::
          {:ok, %{project: Project.t(), membership: ProjectMembership.t()}}
          | {:error, term()}
  def provision_for_org(org, user, opts \\ []) do
    materialize? = Keyword.get(opts, :materialize, materialize_by_default?())

    quiet_transaction(fn ->
      project = insert_sample_project!(org)
      membership = insert_project_membership!(project, user)
      if materialize?, do: sync_project!(project, user)
      %{project: project, membership: membership}
    end)
  end

  # Nobody did what the examples have
  defp quiet_transaction(fun), do: Audit.without(fn -> Repo.transaction(fun) end)

  defp materialize_by_default? do
    Application.get_env(:blackboex, __MODULE__, [])
    |> Keyword.get(:materialize_by_default, true)
  end

  @spec sync_workspace(Project.t(), Blackboex.Accounts.User.t() | nil) ::
          {:ok, sync_result()} | {:error, term()}
  def sync_workspace(project, user \\ nil)

  def sync_workspace(%Project{sample_workspace: true, id: id}, user) do
    quiet_transaction(fn ->
      # Nobody deletes it, and no other server updates it, until this ends
      case Repo.one(from p in Project, where: p.id == ^id, lock: "FOR UPDATE") do
        nil -> Repo.rollback(:deleted)
        project -> sync_project!(project, user)
      end
    end)
  end

  def sync_workspace(%Project{} = project, _user) do
    {:error, {:not_sample_workspace, project.id}}
  end

  @spec sync_all_workspaces(keyword()) :: [sync_result()]
  def sync_all_workspaces(opts \\ []) do
    for project <- opts |> sample_workspace_query() |> Repo.all(),
        {:ok, result} <- [sync_workspace(project)],
        do: result
  end

  @doc """
  Updates the workspaces that have the samples of another version. A problem in one of them does
  not stop the others.
  """
  @spec sync_outdated() :: :ok
  def sync_outdated do
    version = Manifest.version()

    []
    |> sample_workspace_query()
    |> where([p], is_nil(p.sample_manifest_version) or p.sample_manifest_version != ^version)
    |> Repo.all()
    |> Enum.each(&sync_one/1)
  end

  defp sync_one(project) do
    sync_workspace(project)
  rescue
    error ->
      Logger.error(
        "Could not update the samples of project #{project.id}: " <>
          Exception.format(:error, error, __STACKTRACE__)
      )
  end

  @spec dry_run(keyword()) :: %{
          projects: non_neg_integer(),
          apis: non_neg_integer(),
          flows: non_neg_integer(),
          forms: non_neg_integer(),
          chats: non_neg_integer(),
          pages: non_neg_integer(),
          playgrounds: non_neg_integer()
        }
  def dry_run(opts \\ []) do
    projects = opts |> sample_workspace_query() |> Repo.aggregate(:count)

    %{
      projects: projects,
      apis: projects * length(Manifest.list_by_kind(:api)),
      flows: projects * length(Manifest.list_by_kind(:flow)),
      forms: projects * length(Manifest.list_by_kind(:form)),
      chats: projects * length(Manifest.list_by_kind(:chat)),
      pages: projects * length(Manifest.list_by_kind(:page)),
      playgrounds: projects * length(Manifest.list_by_kind(:playground))
    }
  end

  defp sample_workspace_query(opts) do
    base = from p in Project, where: p.sample_workspace == true

    base
    |> maybe_filter(:organization_id, opts[:org_id])
    |> maybe_filter(:id, opts[:project_id])
  end

  defp maybe_filter(query, _field, nil), do: query

  defp maybe_filter(query, field, value) do
    where(query, [p], field(p, ^field) == ^value)
  end

  defp insert_sample_project!(org) do
    %Project{}
    |> Project.changeset(%{
      name: @sample_project_name,
      description: "Initial project with official Blackboex examples.",
      organization_id: org.id,
      sample_workspace: true,
      history_days: nil,
      sample_manifest_version: Manifest.version(),
      sample_synced_at: DateTime.utc_now()
    })
    |> Repo.insert!()
  end

  defp insert_project_membership!(project, user) do
    %ProjectMembership{}
    |> ProjectMembership.changeset(%{
      project_id: project.id,
      user_id: user.id,
      role: :admin
    })
    |> Repo.insert!()
  end

  defp sync_project!(project, user) do
    user = user || sample_actor(project)
    purge_obsolete_samples!(project)
    known = flow_uuids(project)

    flows = upsert_all(:flow, &upsert_flow!(project, user, &1))

    records =
      flows
      |> Map.merge(upsert_all(:form, &upsert_interface!(project, user, &1)))
      |> Map.merge(upsert_all(:chat, &upsert_interface!(project, user, &1)))
      |> Map.merge(upsert_all(:api, &upsert_api!(project, user, &1)))
      |> Map.merge(upsert_all(:playground, &upsert_playground!(project, user, &1, flows)))

    new =
      for sample <- Manifest.list(),
          sample.kind in [:flow, :form, :chat] and sample.sample_uuid not in known,
          do: {sample.kind, sample.id}

    Activity.start!(user, records, new)
    pages = Guide.write!(project, user, records)
    counts = Enum.frequencies_by(records, fn {{kind, _id}, _record} -> kind end)

    # The last thing: whatever changes after this moment was changed by a person
    %{
      project: mark_synced!(project),
      apis: Map.get(counts, :api, 0),
      flows: Map.get(counts, :flow, 0),
      forms: Map.get(counts, :form, 0),
      chats: Map.get(counts, :chat, 0),
      pages: pages,
      playgrounds: Map.get(counts, :playground, 0)
    }
  end

  defp flow_uuids(project) do
    from(f in Flow,
      where: f.project_id == ^project.id and not is_nil(f.sample_uuid),
      select: f.sample_uuid
    )
    |> Repo.all()
  end

  defp upsert_all(kind, fun),
    do:
      for(sample <- Manifest.list_by_kind(kind), into: %{}, do: {{kind, sample.id}, fun.(sample)})

  defp changed_by_person?(_record, %{sample_synced_at: nil}), do: false

  defp changed_by_person?(%{updated_at: updated_at}, %{sample_synced_at: synced_at}),
    do: DateTime.after?(updated_at, synced_at)

  # The first member of the project, or of the organization when the project has none
  defp sample_actor(project) do
    member = from(m in ProjectMembership, where: m.project_id == ^project.id)
    owner = from(m in Membership, where: m.organization_id == ^project.organization_id)
    first_user(member) || first_user(owner)
  end

  defp first_user(memberships) do
    memberships
    |> order_by([m], asc: m.inserted_at)
    |> limit(1)
    |> preload(:user)
    |> Repo.one()
    |> then(&(&1 && &1.user))
  end

  defp mark_synced!(project) do
    project
    |> Project.changeset(%{
      sample_workspace: true,
      sample_manifest_version: Manifest.version(),
      sample_synced_at: DateTime.utc_now()
    })
    |> Repo.update!()
  end

  defp purge_obsolete_samples!(project) do
    purge_obsolete!(Api, project, [:api])
    # The flow of a form or a chat has the identity of the sample, and goes with it
    purge_obsolete!(Flow, project, [:flow, :form, :chat])
    purge_obsolete!(Page, project, [:page])
    purge_obsolete!(Playground, project, [:playground])
  end

  defp purge_obsolete!(schema, project, kinds) do
    current = for kind <- kinds, sample <- Manifest.list_by_kind(kind), do: sample.sample_uuid

    from(r in schema,
      where: r.project_id == ^project.id,
      where: not is_nil(r.sample_uuid),
      where: r.sample_uuid not in ^current
    )
    |> Repo.delete_all()
  end

  defp upsert_api!(project, user, sample) do
    case Repo.get_by(Api, project_id: project.id, sample_uuid: sample.sample_uuid) do
      nil ->
        {:ok, api} = Apis.create_api(api_attrs(project, user, sample))
        write_files!(api, sample.files)

      api ->
        if Enum.any?([api | Apis.list_files(api.id)], &changed_by_person?(&1, project)) do
          api
        else
          {:ok, api} = Apis.update_api(api, api_attrs(project, user, sample))
          write_files!(api, sample.files)
        end
    end
  end

  defp api_attrs(project, user, sample) do
    %{
      name: sample.name,
      description: sample.description,
      organization_id: project.organization_id,
      project_id: project.id,
      user_id: user && user.id,
      template_id: sample.id,
      sample_uuid: sample.sample_uuid,
      sample_manifest_version: Manifest.version(),
      template_type: "computation",
      status: "compiled",
      method: sample.method,
      param_schema: sample.param_schema,
      example_request: sample.example_request,
      example_response: sample.example_response,
      validation_report: sample.validation_report
    }
  end

  defp write_files!(api, files) do
    {:ok, _} =
      Files.upsert_files(
        api,
        [
          %{path: "/src/handler.ex", content: files.handler, file_type: "source"},
          %{path: "/src/helpers.ex", content: files.helpers, file_type: "source"},
          %{path: "/src/request_schema.ex", content: files.request_schema, file_type: "source"},
          %{path: "/src/response_schema.ex", content: files.response_schema, file_type: "source"},
          %{path: "/test/handler_test.ex", content: files.test, file_type: "test"},
          %{path: "/README.md", content: files.readme, file_type: "doc"}
        ],
        %{source: "template"}
      )

    api
  end

  defp upsert_flow!(project, user, sample) do
    user_id = user && user.id
    {:ok, definition} = Flows.bring(sample.definition, sample[:needs], project, user_id)

    attrs = %{
      name: sample.name,
      description: sample.description,
      organization_id: project.organization_id,
      project_id: project.id,
      user_id: user_id,
      definition: definition,
      sample_uuid: sample.sample_uuid,
      sample_manifest_version: Manifest.version()
    }

    case Repo.get_by(Flow, project_id: project.id, sample_uuid: sample.sample_uuid) do
      nil ->
        {:ok, flow} =
          attrs |> Map.put(:slug, free_slug(project, sample[:slug])) |> Flows.create_flow()

        activate(flow)

      flow ->
        if changed_by_person?(flow, project) do
          flow
        else
          {:ok, flow} =
            Flows.update_flow(flow, Map.put(attrs, :status, flow.status), %{origin: "sample"})

          activate(flow)
        end
    end
  end

  # A person can have a flow with the address of a sample. The sample gets another one then
  defp free_slug(_project, nil), do: nil

  defp free_slug(project, slug) do
    taken = from f in Flow, where: f.project_id == ^project.id and f.slug == ^slug
    if Repo.exists?(taken), do: nil, else: slug
  end

  defp activate(flow) do
    case Flows.activate_flow(flow) do
      {:ok, active} -> active
      {:error, _reason} -> flow
    end
  end

  # Its flow has the identity of the sample. What is there stays: people try it and change it
  defp upsert_interface!(project, user, %{kind: kind} = sample) do
    kind = to_string(kind)

    case Repo.get_by(Flow, project_id: project.id, sample_uuid: sample.sample_uuid) do
      nil ->
        identity = %{
          sample_uuid: sample.sample_uuid,
          sample_manifest_version: Manifest.version()
        }

        {:ok, interface} =
          Interfaces.create_from_starter(project, user, kind, sample.id, identity)

        interface

      flow ->
        {:ok, interface} = Interfaces.create(flow, kind)
        interface
    end
  end

  defp upsert_playground!(project, user, sample, flows) do
    attrs = %{
      name: sample.name,
      description: sample.description,
      code: render_playground_code(sample.code, flows),
      organization_id: project.organization_id,
      project_id: project.id,
      user_id: user && user.id,
      sample_uuid: sample.sample_uuid,
      sample_manifest_version: Manifest.version()
    }

    case Repo.get_by(Playground, project_id: project.id, sample_uuid: sample.sample_uuid) do
      nil ->
        {:ok, playground} = Playgrounds.create_playground(attrs)
        playground

      playground ->
        if changed_by_person?(playground, project) do
          playground
        else
          {:ok, playground} = Playgrounds.update_playground(playground, attrs)
          playground
        end
    end
  end

  defp render_playground_code(code, flows) do
    flow_by_uuid = Map.new(flows, fn {_key, flow} -> {flow.sample_uuid, flow} end)

    Regex.replace(
      ~r/\{\{flow:([0-9a-f-]+):(org_id|project_id|flow_slug)\}\}/,
      code,
      fn _match, sample_uuid, field ->
        flow_by_uuid
        |> Map.get(sample_uuid)
        |> render_flow_field(field)
      end
    )
  end

  defp render_flow_field(%{organization_id: organization_id}, "org_id")
       when is_binary(organization_id),
       do: organization_id

  defp render_flow_field(%{project_id: project_id}, "project_id") when is_binary(project_id),
    do: project_id

  defp render_flow_field(%{slug: slug}, "flow_slug") when is_binary(slug), do: slug
  defp render_flow_field(_flow, field), do: "FLOW_#{String.upcase(field)}_NOT_FOUND"
end
