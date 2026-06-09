defmodule Blackboex.PlansTest do
  use Blackboex.DataCase, async: true

  alias Blackboex.Plans

  setup [:create_user_and_org, :create_project, :create_api]

  defp api_subject(api), do: %{type: :api, id: api.id, project_id: api.project_id}

  describe "list/get active plans" do
    test "lists plans for project and finds active plan by artifact", %{
      project: project,
      api: api
    } do
      _draft = plan_fixture(%{project: project, api: api})
      approved = approved_plan_fixture(%{project: project, api: api})

      ids = Plans.list_plans_for_project(project.id) |> Enum.map(& &1.id)
      assert approved.id in ids

      assert Plans.get_plan!(approved.id).id == approved.id
      assert Plans.get_active_plan(api_subject(api)).id == approved.id
    end

    test "returns nil when only drafts exist", %{project: project, api: api} do
      _draft = plan_fixture(%{project: project, api: api})
      assert Plans.get_active_plan(api_subject(api)) == nil
    end
  end

  describe "create_draft_plan/3" do
    test "inserts plan + review steps atomically", %{user: user, api: api} do
      assert {:ok, plan} =
               Plans.create_draft_plan(api_subject(api), user, %{
                 title: "Improve API",
                 user_message: "validate payload",
                 markdown_body: "# Improve API\n",
                 tasks: [
                   %{title: "Add input validation"},
                   %{
                     title: "Add error response",
                     acceptance_criteria: ["422 for invalid payload"]
                   }
                 ]
               })

      assert plan.status == "draft"
      assert Enum.map(plan.tasks, & &1.order) == [0, 1]
      assert Enum.map(plan.tasks, & &1.title) == ["Add input validation", "Add error response"]
    end
  end

  describe "approve_plan/3" do
    test "transitions draft to approved", %{user: user, project: project, api: api} do
      plan = plan_fixture(%{project: project, api: api})

      assert {:ok, approved} =
               Plans.approve_plan(plan, user, %{markdown_body: "Reviewed markdown"})

      assert approved.status == "approved"
      assert approved.markdown_body == "Reviewed markdown"
      assert approved.approved_by_user_id == user.id
      assert approved.approved_at != nil
    end

    test "rejects approval on terminal plan", %{user: user, project: project, api: api} do
      plan = plan_fixture(%{project: project, api: api, status: "done"})

      assert {:error, :already_terminal} =
               Plans.approve_plan(plan, user, %{markdown_body: plan.markdown_body})
    end
  end

  describe "state machine" do
    setup %{project: project, api: api} do
      plan = approved_plan_fixture(%{project: project, api: api})
      %{plan: Plans.get_plan!(plan.id)}
    end

    test "approved -> running -> done", %{plan: plan} do
      assert {:ok, running} = Plans.mark_plan_running(plan)
      assert running.status == "running"

      assert {:ok, done} = Plans.mark_plan_done(running)
      assert done.status == "done"
    end

    test "approved -> failed", %{plan: plan} do
      assert {:ok, failed} = Plans.mark_plan_failed(plan, "boom")
      assert failed.status == "failed"
      assert failed.failure_reason == "boom"
    end

    test "terminal plans reject further transitions", %{plan: plan} do
      {:ok, done} = Plans.mark_plan_done(plan)

      assert {:error, :already_terminal} = Plans.mark_plan_running(done)
      assert {:error, :already_terminal} = Plans.mark_plan_failed(done, "x")
    end
  end

  describe "review steps" do
    test "list_tasks/1 returns ordered steps", %{project: project, api: api} do
      plan = plan_fixture(%{project: project, api: api})
      _second = plan_task_fixture(%{plan: plan, order: 1, title: "Second"})
      _first = plan_task_fixture(%{plan: plan, order: 0, title: "First"})

      assert Plans.list_tasks(plan) |> Enum.map(& &1.title) == ["First", "Second"]
    end
  end
end
