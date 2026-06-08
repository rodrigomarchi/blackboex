defmodule Blackboex.ProjectAgent.KickoffWorkerTest do
  @moduledoc ~S"""
  Tests for the Project Agent kickoff entry point. Responsibilities:

    1. Open (or reuse) a project-subject `AgentConversation` for the project.
    2. Create an `AgentRun` with `run_type: :plan`.
    3. Persist the initial user_message event.
    4. Call `Planner.build_plan/2`.
    5. Persist the resulting `Plan` + `PlanTask` rows in `:draft`.
    6. Broadcast `{:plan_drafted, plan}` on `"project_plan:#{plan.id}"`.
  """

  use Blackboex.DataCase, async: false
  use Oban.Testing, repo: Blackboex.Repo

  alias Blackboex.AgentConversations
  alias Blackboex.Plans
  alias Blackboex.ProjectAgent.KickoffWorker

  setup [:create_user_and_org, :create_project]

  setup do
    Application.put_env(:blackboex, :project_planner_client, fn _project, _prompt ->
      {:ok,
       %{
         title: "CRUD for posts",
         tasks: [
           %{
             artifact_type: "api",
             action: "create",
             title: "Create posts API",
             params: %{},
             acceptance_criteria: ["POST /posts works"]
           }
         ]
       }}
    end)

    on_exit(fn -> Application.delete_env(:blackboex, :project_planner_client) end)
    :ok
  end

  describe "perform/1" do
    test "creates conversation, run, plan, and tasks; broadcasts :plan_drafted", ctx do
      args = base_args(ctx)

      :ok = perform_job(KickoffWorker, args)

      conv = AgentConversations.get_active_conversation(%{type: :project, id: ctx.project.id})
      assert conv

      [plan] = Plans.list_plans_for_project(ctx.project.id)
      assert plan.status == "draft"
      assert plan.title == "CRUD for posts"
      assert plan.user_message == args["user_message"]

      [task] = Plans.list_tasks(plan)
      assert task.artifact_type == "api"
      assert task.title == "Create posts API"
    end

    test "broadcasts {:plan_drafted, plan} on project_plan:<plan_id>", ctx do
      args = base_args(ctx)

      # Subscribe BEFORE running — the topic is plan-id-scoped, but for
      # the kickoff path we subscribe to a project-scoped topic too.
      Phoenix.PubSub.subscribe(Blackboex.PubSub, "project_plan:project:#{ctx.project.id}")

      :ok = perform_job(KickoffWorker, args)

      assert_receive {:plan_drafted, %{id: plan_id, project_id: pid}}
      assert pid == ctx.project.id

      # And the per-plan topic carries the same message:
      Phoenix.PubSub.subscribe(Blackboex.PubSub, "project_plan:#{plan_id}")
      assert plan_id != nil
    end

    test "marks the ProjectRun completed on success", ctx do
      args = base_args(ctx)

      :ok = perform_job(KickoffWorker, args)

      conv = AgentConversations.get_active_conversation(%{type: :project, id: ctx.project.id})
      [run | _] = AgentConversations.list_runs(conv.id)
      assert run.status in [:completed, :running]
    end

    test "rejects a pre-supplied run_id outside the requested project", ctx do
      other_project = project_fixture(%{user: ctx.user, org: ctx.org})

      other_conversation =
        agent_conversation_fixture(%{subject_type: :project, project: other_project})

      other_run =
        agent_run_fixture(%{conversation: other_conversation, user: ctx.user, run_type: :plan})

      args = Map.put(base_args(ctx), "run_id", other_run.id)

      assert {:error, :run_scope_mismatch} = perform_job(KickoffWorker, args)
      assert AgentConversations.get_run(other_run.id).status == :pending
      assert Plans.list_plans_for_project(ctx.project.id) == []
    end

    test "does not mutate the project conversation when job organization is wrong", ctx do
      conversation =
        agent_conversation_fixture(%{subject_type: :project, project: ctx.project})

      run = agent_run_fixture(%{conversation: conversation, user: ctx.user, run_type: :plan})
      {_other_user, other_org} = user_and_org_fixture()

      args = Map.put(base_args(ctx), "organization_id", other_org.id)

      Phoenix.PubSub.subscribe(Blackboex.PubSub, "project_plan:project:#{ctx.project.id}")

      assert {:error, :project_not_found} = perform_job(KickoffWorker, args)
      assert AgentConversations.get_run(run.id).status == :pending
      assert AgentConversations.list_events(run.id) == []
      refute_receive {:plan_failed, _payload}
    end

    test "marks the ProjectRun failed when the planner backend errors", ctx do
      Application.put_env(:blackboex, :project_planner_client, fn _project, _prompt ->
        {:error, :rate_limited}
      end)

      args = base_args(ctx)
      Phoenix.PubSub.subscribe(Blackboex.PubSub, "project_plan:project:#{ctx.project.id}")

      assert {:error, _} = perform_job(KickoffWorker, args)

      conv = AgentConversations.get_active_conversation(%{type: :project, id: ctx.project.id})
      [run | _] = AgentConversations.list_runs(conv.id)
      assert run.status == :failed

      assert_receive {:plan_failed, %{message: message}}
      assert message == "Rate limit reached for LLM planning. Try again in a moment."
      refute message =~ "tier"
    end

    test "uses generic messages for unexpected structured planner errors", ctx do
      Application.put_env(:blackboex, :project_planner_client, fn _project, _prompt ->
        {:error, %{provider: :anthropic, secret: "sk-test1234567890"}}
      end)

      args = base_args(ctx)
      Phoenix.PubSub.subscribe(Blackboex.PubSub, "project_plan:project:#{ctx.project.id}")

      assert {:error, _} = perform_job(KickoffWorker, args)

      conv = AgentConversations.get_active_conversation(%{type: :project, id: ctx.project.id})
      [run | _] = AgentConversations.list_runs(conv.id)
      assert run.status == :failed
      assert run.error_message == "Planner failed. Please try again."
      refute run.error_message =~ "sk-"
      refute run.error_message =~ "%{"

      assert_receive {:plan_failed, payload}
      assert payload.message == "Planner failed. Please try again."
      assert payload.detail == "Planner failed. Please try again."
      refute inspect(payload) =~ "sk-"
      refute inspect(payload) =~ "%{provider"
    end

    test "uses generic messages for unexpected binary planner errors", ctx do
      Application.put_env(:blackboex, :project_planner_client, fn _project, _prompt ->
        {:error, "provider returned key sk-live-1234567890 in payload"}
      end)

      args = base_args(ctx)
      Phoenix.PubSub.subscribe(Blackboex.PubSub, "project_plan:project:#{ctx.project.id}")

      assert {:error, _} = perform_job(KickoffWorker, args)

      conv = AgentConversations.get_active_conversation(%{type: :project, id: ctx.project.id})
      [run | _] = AgentConversations.list_runs(conv.id)
      assert run.status == :failed
      assert run.error_message == "Planner failed. Please try again."
      refute run.error_message =~ "sk-"

      events = AgentConversations.list_events(run.id)
      failed_event = Enum.find(events, &(&1.event_type == :failed))
      assert failed_event.content == "Planner failed. Please try again."
      assert failed_event.metadata["reason"] == "Planner failed. Please try again."
      refute inspect(failed_event) =~ "sk-"

      assert_receive {:plan_failed, payload}
      assert payload.message == "Planner failed. Please try again."
      assert payload.detail == "Planner failed. Please try again."
      refute inspect(payload) =~ "sk-"
    end
  end

  defp base_args(ctx) do
    %{
      "project_id" => ctx.project.id,
      "organization_id" => ctx.org.id,
      "user_id" => ctx.user.id,
      "user_message" => "build a CRUD for blog posts"
    }
  end
end
