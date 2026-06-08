defmodule Blackboex.ProjectAgentTest do
  @moduledoc """
  Tests for the public Project Agent facade.
  """

  use Blackboex.DataCase, async: false
  use Oban.Testing, repo: Blackboex.Repo

  alias Blackboex.AgentConversations
  alias Blackboex.Plans
  alias Blackboex.Plans.MarkdownRenderer
  alias Blackboex.ProjectAgent
  alias Blackboex.ProjectAgent.KickoffWorker
  alias Blackboex.Repo

  setup [:create_user_and_org, :create_project]

  describe "start_planning/3" do
    test "opens a conversation+run, enqueues the kickoff worker", ctx do
      assert {:ok, conversation, run} =
               ProjectAgent.start_planning(ctx.project, ctx.user, "build a CRUD")

      assert conversation.project_id == ctx.project.id
      assert conversation.subject_type == :project
      assert run.run_type == :plan
      assert run.trigger_message == "build a CRUD"
      assert run.status in [:pending, :running]

      assert AgentConversations.get_active_conversation(%{type: :project, id: ctx.project.id}).id ==
               conversation.id

      assert_enqueued(
        worker: Blackboex.ProjectAgent.KickoffWorker,
        args: %{
          "project_id" => ctx.project.id,
          "organization_id" => ctx.org.id,
          "user_id" => ctx.user.id,
          "user_message" => "build a CRUD"
        }
      )
    end

    test "rejects malformed and empty messages without enqueueing", ctx do
      assert {:error, :invalid_message} = ProjectAgent.start_planning(ctx.project, ctx.user, nil)
      assert {:error, :empty_message} = ProjectAgent.start_planning(ctx.project, ctx.user, "  ")

      assert {:error, :message_too_long} =
               ProjectAgent.start_planning(ctx.project, ctx.user, String.duplicate("a", 10_001))

      refute_enqueued(worker: Blackboex.ProjectAgent.KickoffWorker)
    end

    test "requires project access before enqueueing", ctx do
      member = user_fixture()
      {:ok, _membership} = Blackboex.Organizations.add_member(ctx.org, member, :member)

      assert {:error, :forbidden} =
               ProjectAgent.start_planning(ctx.project, member, "build a CRUD")

      refute_enqueued(worker: Blackboex.ProjectAgent.KickoffWorker)
    end

    test "maps kickoff conflicts to :agent_busy", ctx do
      assert {:ok, _conversation, _run} =
               ProjectAgent.start_planning(ctx.project, ctx.user, "first")

      assert {:error, :agent_busy} =
               ProjectAgent.start_planning(ctx.project, ctx.user, "second")
    end
  end

  describe "approve_and_run/3" do
    test "approves a draft plan and enqueues PlanRunnerWorker", ctx do
      plan = plan_fixture(Map.take(ctx, [:user, :org, :project]))
      _t = plan_task_fixture(%{plan: plan, artifact_type: "api", action: "create"})

      markdown =
        plan |> Repo.preload(:tasks) |> MarkdownRenderer.render()

      assert {:ok, approved} =
               ProjectAgent.approve_and_run(plan, ctx.user, %{markdown_body: markdown})

      assert approved.status == "approved"
      assert Plans.get_plan!(approved.id).status == "approved"

      assert_enqueued(
        worker: Blackboex.ProjectAgent.PlanRunnerWorker,
        args: %{"plan_id" => approved.id}
      )
    end

    test "returns the same {:error, :concurrent_active_plan} as Plans.approve_plan", ctx do
      first = plan_fixture(Map.take(ctx, [:user, :org, :project]))
      _t1 = plan_task_fixture(%{plan: first, artifact_type: "api", action: "create"})

      md1 = first |> Repo.preload(:tasks) |> MarkdownRenderer.render()
      {:ok, _approved} = Plans.approve_plan(first, ctx.user, %{markdown_body: md1})

      second = plan_fixture(Map.take(ctx, [:user, :org, :project]))
      _t2 = plan_task_fixture(%{plan: second, artifact_type: "api", action: "create"})
      md2 = second |> Repo.preload(:tasks) |> MarkdownRenderer.render()

      result = ProjectAgent.approve_and_run(second, ctx.user, %{markdown_body: md2})

      assert match?({:error, :concurrent_active_plan}, result) or
               match?({:error, %Ecto.Changeset{}}, result)
    end

    test "requires project access before approving and enqueueing", ctx do
      plan = plan_fixture(Map.take(ctx, [:user, :org, :project]))
      _task = plan_task_fixture(%{plan: plan, artifact_type: "api", action: "create"})
      plan = Plans.get_plan!(plan.id) |> Repo.preload(:tasks)
      markdown = MarkdownRenderer.render(plan)
      outsider = user_fixture()

      assert {:error, :forbidden} =
               ProjectAgent.approve_and_run(plan, outsider, %{markdown_body: markdown})

      assert Plans.get_plan!(plan.id).status == "draft"
      refute_enqueued(worker: Blackboex.ProjectAgent.PlanRunnerWorker)
    end
  end

  describe "start_continuation/3" do
    test "creates a draft continuation and enqueues KickoffWorker", ctx do
      partial = partial_plan_fixture(Map.take(ctx, [:user, :org, :project]))

      assert {:ok, draft} = ProjectAgent.start_continuation(ctx.project, ctx.user, partial)
      assert draft.status == "draft"
      assert draft.parent_plan_id == partial.id

      assert_enqueued(
        worker: KickoffWorker,
        args: %{
          "continuation" => true,
          "parent_plan_id" => partial.id,
          "plan_id" => draft.id,
          "project_id" => ctx.project.id
        }
      )
    end

    test "rolls back the draft when continuation kickoff is busy", ctx do
      partial = partial_plan_fixture(Map.take(ctx, [:user, :org, :project]))

      assert {:ok, _job} =
               %{
                 "project_id" => ctx.project.id,
                 "organization_id" => ctx.org.id,
                 "user_id" => ctx.user.id,
                 "user_message" => "already running"
               }
               |> KickoffWorker.new()
               |> Oban.insert()

      assert {:error, :agent_busy} =
               ProjectAgent.start_continuation(ctx.project, ctx.user, partial)

      refute Enum.any?(Plans.list_plans_for_project(ctx.project.id), &(&1.status == "draft"))
    end
  end
end
