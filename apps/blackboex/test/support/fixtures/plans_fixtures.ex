defmodule Blackboex.PlansFixtures do
  @moduledoc """
  Test helpers for creating `Plan` and `PlanTask` entities. Uses `Repo`
  directly so fixtures do not couple to the (M2) `Plans` facade.
  """

  alias Blackboex.AccountsFixtures
  alias Blackboex.AgentConversations
  alias Blackboex.Plans.Plan
  alias Blackboex.Plans.PlanTask
  alias Blackboex.Repo

  @doc """
  Creates a `Plan` for the given (or auto-created) subject.

  Options:
    * `:subject` — a `%{type:, id:, project_id:}` map identifying the plan
      subject. Defaults to the `:project` subject (a project plan).
    * `:project` — the Project (auto-created if absent); also the subject for
      the default `:project` plan.
    * `:user`, `:org` — forwarded to project auto-creation
    * `:status` — default `"draft"`
    * `:title`, `:user_message`, `:markdown_body`, `:run_id`,
      `:parent_plan_id`, `:approved_by_user_id`, `:approved_at`,
      `:failure_reason`, `:model_tier_caps` — passed through.
  """
  @spec plan_fixture(map()) :: Plan.t()
  def plan_fixture(attrs \\ %{}) do
    project =
      attrs[:project] ||
        Blackboex.ProjectsFixtures.project_fixture(Map.take(attrs, [:user, :org]))

    subject = resolve_subject(attrs, project)

    known_keys = [:project, :user, :org, :subject]
    extra = Map.drop(attrs, known_keys)

    base =
      %{
        subject_type: subject.type,
        project_id: subject.project_id,
        status: "draft",
        title: "Test Plan",
        user_message: "build a CRUD for blog posts",
        markdown_body: "# Test Plan\n\n- [ ] Step 1\n",
        model_tier_caps: %{}
      }
      |> put_subject_fk(subject)

    # Match production: every Plan is linked to a subject `AgentRun` on the
    # subject's active `AgentConversation`. Fixtures auto-wire one when
    # `:run_id` isn't explicitly provided so conversation-scoped lookups find
    # the plan.
    final_attrs = Map.merge(base, extra) |> ensure_run_id(subject, attrs)

    {:ok, plan} =
      %Plan{}
      |> Plan.changeset(final_attrs)
      |> Repo.insert()

    plan
  end

  @spec resolve_subject(map(), Blackboex.Projects.Project.t()) :: map()
  defp resolve_subject(%{subject: %{type: _, id: _, project_id: _} = subject}, _project),
    do: subject

  defp resolve_subject(_attrs, project),
    do: %{type: :project, id: project.id, project_id: project.id}

  defp put_subject_fk(attrs, %{type: :project}), do: attrs
  defp put_subject_fk(attrs, %{type: :api, id: id}), do: Map.put(attrs, :api_id, id)
  defp put_subject_fk(attrs, %{type: :flow, id: id}), do: Map.put(attrs, :flow_id, id)
  defp put_subject_fk(attrs, %{type: :page, id: id}), do: Map.put(attrs, :page_id, id)
  defp put_subject_fk(attrs, %{type: :playground, id: id}), do: Map.put(attrs, :playground_id, id)

  @spec ensure_run_id(map(), map(), map()) :: map()
  defp ensure_run_id(%{run_id: id} = attrs, _subject, _input) when is_binary(id), do: attrs

  defp ensure_run_id(attrs, subject, input) do
    user_id =
      case input[:user] do
        %{id: id} -> id
        _ -> AccountsFixtures.user_fixture().id
      end

    project = input[:project] || %{organization_id: org_id_for(subject)}

    {:ok, conv} =
      AgentConversations.get_or_create_active_conversation(%{
        type: subject.type,
        id: subject.id,
        organization_id: project.organization_id,
        project_id: subject.project_id
      })

    {:ok, run} =
      AgentConversations.create_run(%{
        conversation_id: conv.id,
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

  defp org_id_for(%{project_id: project_id}) do
    Blackboex.Repo.get!(Blackboex.Projects.Project, project_id).organization_id
  end

  @doc """
  Creates a `PlanTask` for the given (or auto-created) plan.

  Auto-assigns `:order` to the next available position if not provided.
  """
  @spec plan_task_fixture(map()) :: PlanTask.t()
  def plan_task_fixture(attrs \\ %{}) do
    plan = attrs[:plan] || plan_fixture(Map.take(attrs, [:project, :user, :org]))

    known_keys = [:plan, :project, :user, :org]
    extra = Map.drop(attrs, known_keys)

    order = Map.get(extra, :order, next_order(plan.id))
    kind = Map.get(extra, :kind, "artifact")

    base = task_base(kind, plan.id, order)

    final_attrs =
      base
      |> Map.merge(Map.drop(extra, [:order]))
      |> Map.put(:order, order)

    {:ok, task} =
      %PlanTask{}
      |> PlanTask.changeset(final_attrs)
      |> Repo.insert()

    task
  end

  # `artifact` tasks (project plans) carry artifact_type/action; `step` tasks
  # (leaf plans) carry neither.
  defp task_base("step", plan_id, order) do
    %{
      plan_id: plan_id,
      order: order,
      kind: "step",
      title: "Add input validation",
      params: %{},
      acceptance_criteria: [],
      status: "pending"
    }
  end

  defp task_base(_artifact, plan_id, order) do
    %{
      plan_id: plan_id,
      order: order,
      kind: "artifact",
      artifact_type: "api",
      action: "create",
      title: "Create posts API",
      params: %{},
      acceptance_criteria: [],
      status: "pending"
    }
  end

  @doc """
  Builds a Plan in `:approved` state with one approved task. Useful for
  asserting concurrency invariants.
  """
  @spec approved_plan_fixture(map()) :: Plan.t()
  def approved_plan_fixture(attrs \\ %{}) do
    extra = Map.drop(attrs, [:project, :user, :org])

    plan =
      plan_fixture(
        Map.merge(
          attrs,
          Map.merge(extra, %{
            status: "approved",
            approved_at: DateTime.utc_now()
          })
        )
      )

    _task = plan_task_fixture(%{plan: plan})
    plan
  end

  @doc """
  Builds a Plan in `:partial` state with one `:done` and one `:failed`
  task — the canonical "needs continuation" shape.
  """
  @spec partial_plan_fixture(map()) :: Plan.t()
  def partial_plan_fixture(attrs \\ %{}) do
    extra = Map.drop(attrs, [:project, :user, :org])

    plan =
      plan_fixture(
        Map.merge(
          attrs,
          Map.merge(extra, %{status: "partial", failure_reason: "task 2 failed"})
        )
      )

    _done = plan_task_fixture(%{plan: plan, status: "done", order: 0})
    _failed = plan_task_fixture(%{plan: plan, status: "failed", order: 1, error_message: "boom"})
    plan
  end

  @doc """
  Named setup: creates a `Plan` for an existing user + org + project.

      setup [:register_and_log_in_user, :create_project, :create_plan]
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

  @doc """
  Named setup: creates a partial `Plan` (one `:done`, one `:failed` task).
  """
  @spec create_partial_plan(map()) :: map()
  def create_partial_plan(%{project: _project} = ctx) do
    %{partial_plan: partial_plan_fixture(Map.take(ctx, [:project, :user, :org]))}
  end

  defp next_order(plan_id) do
    import Ecto.Query, only: [from: 2]

    max =
      Repo.one(from t in PlanTask, where: t.plan_id == ^plan_id, select: max(t.order)) || -1

    max + 1
  end
end
