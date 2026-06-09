defmodule Blackboex.PlansFixtures do
  @moduledoc """
  Test helpers for artifact-scoped `Plan` and `PlanTask` entities.
  """

  alias Blackboex.AccountsFixtures
  alias Blackboex.AgentConversations
  alias Blackboex.Plans.Plan
  alias Blackboex.Plans.PlanTask
  alias Blackboex.Repo

  @doc """
  Creates a `Plan` for the given subject.

  Options:
    * `:subject` — `%{type:, id:, project_id:}` identifying an api/flow/page/playground.
      Defaults to a freshly created API subject.
    * `:project`, `:user`, `:org` — forwarded to subject auto-creation.
    * `:status`, `:title`, `:user_message`, `:markdown_body`, `:run_id`,
      `:approved_by_user_id`, `:approved_at`, `:failure_reason` — passed through.
  """
  @spec plan_fixture(map()) :: Plan.t()
  def plan_fixture(attrs \\ %{}) do
    {user, org, project} = fixture_context(attrs)

    attrs =
      attrs
      |> Map.put_new(:user, user)
      |> Map.put_new(:org, org)
      |> Map.put_new(:project, project)

    subject = resolve_subject(attrs, project)

    base =
      %{
        subject_type: subject.type,
        project_id: subject.project_id,
        status: "draft",
        title: "Test Plan",
        user_message: "add validation",
        markdown_body: "# Test Plan\n\n1. Add validation\n"
      }
      |> put_subject_fk(subject)

    final_attrs =
      attrs
      |> Map.drop([:project, :user, :org, :subject])
      |> then(&Map.merge(base, &1))
      |> ensure_run_id(subject, attrs)

    {:ok, plan} =
      %Plan{}
      |> Plan.changeset(final_attrs)
      |> Repo.insert()

    plan
  end

  defp fixture_context(%{project: project, user: user, org: org}), do: {user, org, project}

  defp fixture_context(%{project: project} = attrs), do: context_from_project(project, attrs)

  defp fixture_context(%{subject: %{project_id: project_id}} = attrs) do
    project = Repo.get!(Blackboex.Projects.Project, project_id)
    context_from_project(project, attrs)
  end

  defp fixture_context(%{user: _} = attrs), do: create_project_context(attrs)
  defp fixture_context(%{org: _} = attrs), do: create_project_context(attrs)
  defp fixture_context(_attrs), do: fresh_project_context()

  defp context_from_project(project, attrs) do
    org = attrs[:org] || Repo.get!(Blackboex.Organizations.Organization, project.organization_id)
    user = attrs[:user] || project_member_user(project)
    {user, org, project}
  end

  defp create_project_context(attrs) do
    user = attrs[:user] || AccountsFixtures.user_fixture()
    org = attrs[:org] || Blackboex.OrganizationsFixtures.org_fixture(%{user: user})
    project = Blackboex.ProjectsFixtures.project_fixture(%{user: user, org: org})
    {user, org, project}
  end

  defp fresh_project_context do
    {user, org} = Blackboex.OrganizationsFixtures.user_and_org_fixture()
    project = Blackboex.ProjectsFixtures.project_fixture(%{user: user, org: org})
    {user, org, project}
  end

  defp project_member_user(project) do
    import Ecto.Query, only: [from: 2]

    user_id =
      Repo.one(
        from(pm in Blackboex.Projects.ProjectMembership,
          where: pm.project_id == ^project.id,
          select: pm.user_id,
          limit: 1
        )
      )

    Repo.get!(Blackboex.Accounts.User, user_id)
  end

  defp resolve_subject(%{subject: %{type: type, id: _, project_id: _} = subject}, _project)
       when type in [:api, :flow, :page, :playground],
       do: subject

  defp resolve_subject(attrs, project) do
    api_attrs =
      attrs
      |> Map.take([:user, :org])
      |> Map.put(:project, project)

    api = attrs[:api] || Blackboex.ApisFixtures.api_fixture(api_attrs)
    %{type: :api, id: api.id, project_id: api.project_id}
  end

  defp put_subject_fk(attrs, %{type: :api, id: id}), do: Map.put(attrs, :api_id, id)
  defp put_subject_fk(attrs, %{type: :flow, id: id}), do: Map.put(attrs, :flow_id, id)
  defp put_subject_fk(attrs, %{type: :page, id: id}), do: Map.put(attrs, :page_id, id)
  defp put_subject_fk(attrs, %{type: :playground, id: id}), do: Map.put(attrs, :playground_id, id)

  defp ensure_run_id(%{run_id: id} = attrs, _subject, _input) when is_binary(id), do: attrs

  defp ensure_run_id(attrs, subject, input) do
    user_id =
      case input[:user] do
        %{id: id} -> id
        _ -> AccountsFixtures.user_fixture().id
      end

    project = input[:project] || Repo.get!(Blackboex.Projects.Project, subject.project_id)

    {:ok, conversation} =
      AgentConversations.get_or_create_active_conversation(%{
        type: subject.type,
        id: subject.id,
        organization_id: project.organization_id,
        project_id: subject.project_id
      })

    {:ok, run} =
      AgentConversations.create_run(%{
        conversation_id: conversation.id,
        subject_type: subject.type,
        subject_id: subject.id,
        project_id: subject.project_id,
        organization_id: project.organization_id,
        user_id: user_id,
        run_type: :plan,
        status: :completed,
        trigger_message: "fixture"
      })

    Map.put(attrs, :run_id, run.id)
  end

  @doc """
  Creates a simple review step for a plan.
  """
  @spec plan_task_fixture(map()) :: PlanTask.t()
  def plan_task_fixture(attrs \\ %{}) do
    plan = attrs[:plan] || plan_fixture(Map.take(attrs, [:project, :user, :org, :api]))

    extra = Map.drop(attrs, [:plan, :project, :user, :org, :api])
    order = Map.get(extra, :order, next_order(plan.id))

    final_attrs =
      %{
        plan_id: plan.id,
        order: order,
        title: "Add input validation",
        acceptance_criteria: ["rejects blank input"]
      }
      |> Map.merge(Map.put(extra, :order, order))

    {:ok, task} =
      %PlanTask{}
      |> PlanTask.changeset(final_attrs)
      |> Repo.insert()

    task
  end

  @doc """
  Builds an approved artifact plan with one review step.
  """
  @spec approved_plan_fixture(map()) :: Plan.t()
  def approved_plan_fixture(attrs \\ %{}) do
    plan =
      plan_fixture(
        Map.merge(attrs, %{
          status: "approved",
          approved_at: DateTime.utc_now()
        })
      )

    _task = plan_task_fixture(%{plan: plan})
    plan
  end

  @doc """
  Named setup: creates a `Plan` for an existing user + org + project.
  """
  @spec create_plan(map()) :: map()
  def create_plan(%{project: _project} = ctx) do
    %{plan: plan_fixture(Map.take(ctx, [:project, :user, :org]))}
  end

  @doc """
  Named setup: creates a `Plan` and one `PlanTask`.
  """
  @spec create_plan_task(map()) :: map()
  def create_plan_task(%{plan: plan} = _ctx) do
    %{plan_task: plan_task_fixture(%{plan: plan})}
  end

  def create_plan_task(%{project: _project} = ctx) do
    plan = plan_fixture(Map.take(ctx, [:project, :user, :org]))
    %{plan: plan, plan_task: plan_task_fixture(%{plan: plan})}
  end

  defp next_order(plan_id) do
    import Ecto.Query, only: [from: 2]

    max =
      Repo.one(from t in PlanTask, where: t.plan_id == ^plan_id, select: max(t.order)) || -1

    max + 1
  end
end
