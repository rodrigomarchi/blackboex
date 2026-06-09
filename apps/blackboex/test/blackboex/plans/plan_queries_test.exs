defmodule Blackboex.Plans.PlanQueriesTest do
  use Blackboex.DataCase, async: true

  alias Blackboex.Plans.PlanQueries

  setup [:create_user_and_org, :create_project, :create_api]

  describe "for_project/2" do
    test "returns plans for the project ordered by inserted_at desc", %{
      user: user,
      org: org,
      project: project,
      api: api
    } do
      other_project = Blackboex.ProjectsFixtures.project_fixture(%{user: user, org: org})
      _other = plan_fixture(%{user: user, org: org, project: other_project, title: "Other"})

      _first = plan_fixture(%{project: project, api: api, title: "First"})
      :timer.sleep(10)
      second = plan_fixture(%{project: project, api: api, title: "Second"})

      [first | _] = Repo.all(PlanQueries.for_project(project.id))
      assert first.id == second.id
    end

    test "filters by status", %{project: project, api: api} do
      _draft = plan_fixture(%{project: project, api: api, title: "D"})
      approved = approved_plan_fixture(%{project: project, api: api, title: "A"})

      assert [%{id: id}] = Repo.all(PlanQueries.for_project(project.id, status: "approved"))
      assert id == approved.id
    end
  end

  describe "active_for_subject/2" do
    test "returns only approved or running plans", %{project: project, api: api} do
      _draft = plan_fixture(%{project: project, api: api})
      approved = approved_plan_fixture(%{project: project, api: api})

      assert [%{id: id}] = Repo.all(PlanQueries.active_for_subject(:api, api.id))
      assert id == approved.id
    end

    test "returns empty when no active plan", %{project: project, api: api} do
      _draft = plan_fixture(%{project: project, api: api})
      assert Repo.all(PlanQueries.active_for_subject(:api, api.id)) == []
    end
  end

  describe "for_conversation/2 and active_for_conversation/1" do
    test "finds plans through their anchoring run", %{project: project, api: api} do
      approved = approved_plan_fixture(%{project: project, api: api})
      run = Blackboex.AgentConversations.get_run!(approved.run_id)

      assert [%{id: id}] = Repo.all(PlanQueries.for_conversation(run.conversation_id))
      assert id == approved.id

      assert %{id: active_id} = Repo.one(PlanQueries.active_for_conversation(run.conversation_id))
      assert active_id == approved.id
    end
  end

  describe "tasks_for_plan/1" do
    test "returns tasks ordered by order", %{project: project, api: api} do
      plan = plan_fixture(%{project: project, api: api})
      _second = plan_task_fixture(%{plan: plan, order: 1, title: "Second"})
      _first = plan_task_fixture(%{plan: plan, order: 0, title: "First"})

      assert Repo.all(PlanQueries.tasks_for_plan(plan.id)) |> Enum.map(& &1.title) == [
               "First",
               "Second"
             ]
    end
  end
end
