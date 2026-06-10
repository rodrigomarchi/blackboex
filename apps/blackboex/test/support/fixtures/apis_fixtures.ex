defmodule Blackboex.ApisFixtures do
  @moduledoc """
  Test helpers for creating API entities.
  """

  alias Blackboex.Apis
  alias Blackboex.Apis.{ApiKey, InvocationLog, MetricRollup}
  alias Blackboex.ArtifactProposals
  alias Blackboex.ArtifactProposals.ArtifactProposal
  alias Blackboex.Repo

  @doc """
  Creates an API for the given user and organization.

  ## Options

    * `:user` - the owner user (required, or provide via `:user` + `:org`)
    * `:org` - the organization (required, or auto-created with user)
    * `:name` - API name (default: auto-generated)
    * `:template_type` - template type (default: "computation")
    * Any additional attrs are passed through to `Apis.create_api/1`

  Returns the API struct.
  """
  @spec api_fixture(map()) :: Blackboex.Apis.Api.t()
  def api_fixture(attrs \\ %{}) do
    {user, org} =
      case {attrs[:user], attrs[:org]} do
        {nil, nil} ->
          Blackboex.OrganizationsFixtures.user_and_org_fixture()

        {user, nil} ->
          {user, Blackboex.OrganizationsFixtures.org_fixture(%{user: user})}

        {nil, org} ->
          {Blackboex.AccountsFixtures.user_fixture(), org}

        {user, org} ->
          {user, org}
      end

    project =
      attrs[:project] || Blackboex.Projects.get_default_project(org.id) ||
        Blackboex.ProjectsFixtures.project_fixture(%{user: user, org: org})

    known_keys = [:user, :org, :project, :name, :template_type]
    extra = Map.drop(attrs, known_keys)

    {:ok, api} =
      Apis.create_api(
        Map.merge(
          %{
            name: attrs[:name] || "Test API #{System.unique_integer([:positive])}",
            template_type: attrs[:template_type] || "computation",
            organization_id: org.id,
            project_id: project.id,
            user_id: user.id
          },
          extra
        )
      )

    api
  end

  @doc """
  Named setup: creates an API for existing user + org in context.

  Requires `:user` and `:org` in context.

  Usage: `setup [:register_and_log_in_user, :create_org, :create_api]`
  """
  @spec create_api(map()) :: map()
  def create_api(%{user: user, org: org} = context) do
    project =
      context[:project] || Blackboex.Projects.get_default_project(org.id) ||
        Blackboex.ProjectsFixtures.project_fixture(%{user: user, org: org})

    api = api_fixture(%{user: user, org: org, project: project})
    %{api: api, project: project}
  end

  @doc """
  Named setup: creates org + API for existing user in context.

  Requires `:user` in context (e.g. from `register_and_log_in_user`).

  Usage: `setup [:register_and_log_in_user, :create_org_and_api]`
  """
  @spec create_org_and_api(map()) :: map()
  def create_org_and_api(%{user: user}) do
    org = Blackboex.OrganizationsFixtures.org_fixture(%{user: user})

    project =
      Blackboex.Projects.get_default_project(org.id) ||
        Blackboex.ProjectsFixtures.project_fixture(%{user: user, org: org})

    api = api_fixture(%{user: user, org: org, project: project})
    %{org: org, api: api, project: project}
  end

  @doc """
  Creates an artifact proposal for the given API.

  Provide `:run` or the fixture will create an edit run in the API's conversation.
  """
  @spec api_artifact_proposal_fixture(Blackboex.Apis.Api.t(), map()) :: ArtifactProposal.t()
  def api_artifact_proposal_fixture(api, attrs \\ %{}) do
    user_id = api_proposal_user_id(api, attrs)
    run = api_proposal_run(api, attrs, user_id)

    {:ok, proposal} =
      ArtifactProposals.create_proposal(api, api_proposal_attrs(api, attrs, run, user_id))

    proposal
  end

  defp api_proposal_user_id(api, attrs) do
    attrs[:created_by_id] || attrs[:user_id] || api.user_id
  end

  defp api_proposal_run(_api, %{run: run}, _user_id), do: run

  defp api_proposal_run(api, attrs, user_id) do
    conversation = attrs[:conversation] || get_or_create_api_conversation(api)

    Blackboex.AgentConversationsFixtures.agent_run_fixture(%{
      conversation: conversation,
      subject_type: :api,
      subject_id: api.id,
      organization_id: api.organization_id,
      project_id: api.project_id,
      user_id: user_id,
      run_type: :edit,
      trigger_message: attrs[:summary] || "Edit API"
    })
  end

  defp api_proposal_attrs(_api, attrs, run, user_id) do
    extra = Map.drop(attrs, [:conversation, :run, :user_id, :files, :api_attrs])

    Map.merge(
      %{
        run_id: run.id,
        created_by_id: user_id,
        summary: "Generated artifact proposal",
        payload: %{
          files: attrs[:files] || attrs["files"] || default_api_proposal_files(),
          api_attrs: attrs[:api_attrs] || attrs["api_attrs"] || %{}
        }
      },
      extra
    )
  end

  defp default_api_proposal_files do
    [
      %{
        path: "/src/handler.ex",
        content: "def handle(_), do: %{ok: true}",
        file_type: "source"
      }
    ]
  end

  defp get_or_create_api_conversation(api) do
    {:ok, conversation} =
      Blackboex.AgentConversations.get_or_create_active_conversation(%{
        type: :api,
        id: api.id,
        organization_id: api.organization_id,
        project_id: api.project_id
      })

    conversation
  end

  @doc """
  Creates an API key for the given API.

  Returns `{plain_key, api_key}` tuple.
  """
  @spec api_key_fixture(Blackboex.Apis.Api.t(), map()) :: {String.t(), ApiKey.t()}
  def api_key_fixture(api, attrs \\ %{}) do
    {:ok, plain_key, api_key} =
      Apis.Keys.create_key(
        api,
        Map.merge(
          %{label: "Test Key", organization_id: api.organization_id, project_id: api.project_id},
          attrs
        )
      )

    {plain_key, api_key}
  end

  @doc """
  Inserts an invocation log for the given API.

  ## Required

    * `:api_id` - the API ID

  ## Optional

    * `:method` - HTTP method (default: "POST")
    * `:path` - request path (default: "/api/test")
    * `:status_code` - HTTP status (default: 200)
    * `:duration_ms` - duration in ms (default: 50)
    * `:ip_address` - client IP (default: "127.0.0.1")
    * Any other InvocationLog fields

  Returns the invocation log struct.
  """
  @spec invocation_log_fixture(map()) :: InvocationLog.t()
  def invocation_log_fixture(attrs) do
    attrs =
      if Map.has_key?(attrs, :project_id) do
        attrs
      else
        case attrs[:api_id] do
          nil ->
            attrs

          api_id ->
            api = Blackboex.Repo.get!(Blackboex.Apis.Api, api_id)
            Map.put(attrs, :project_id, api.project_id)
        end
      end

    %InvocationLog{}
    |> InvocationLog.changeset(
      Map.merge(
        %{
          method: "POST",
          path: "/api/test",
          status_code: 200,
          duration_ms: 50,
          request_body_size: 0,
          response_body_size: 100,
          ip_address: "127.0.0.1"
        },
        attrs
      )
    )
    |> Repo.insert!()
  end

  @doc """
  Inserts a metric rollup for the given API.

  ## Required

    * `:api_id` - the API ID
    * `:date` - the date
    * `:hour` - the hour (0-23)

  ## Optional

    * `:invocations` - total invocations (default: 0)
    * `:errors` - error count (default: 0)
    * `:unique_consumers` - unique consumer count (default: 0)
    * `:avg_duration_ms` - average duration (default: 0.0)
    * `:p95_duration_ms` - p95 duration (default: 0.0)

  Returns the metric rollup struct.
  """
  @spec metric_rollup_fixture(map()) :: MetricRollup.t()
  def metric_rollup_fixture(attrs) do
    %MetricRollup{}
    |> MetricRollup.changeset(
      Map.merge(
        %{
          invocations: 0,
          errors: 0,
          unique_consumers: 0,
          avg_duration_ms: 0.0,
          p95_duration_ms: 0.0
        },
        attrs
      )
    )
    |> Repo.insert!()
  end
end
