defmodule Blackboex.Plans.ConcurrentApprovalTest do
  @moduledoc """
  Verifies the partial-unique-index race wrapping in `Plans.approve_plan/3`.
  """

  use Blackboex.DataCase, async: true

  alias Blackboex.Plans

  setup [:create_user_and_org, :create_project, :create_api]

  test "second approval for the same artifact gets {:error, :concurrent_active_plan}",
       %{user: user, project: project, api: api} do
    plan_a = plan_fixture(%{project: project, api: api})
    plan_b = plan_fixture(%{project: project, api: api})

    assert {:ok, %{status: "approved"}} =
             Plans.approve_plan(plan_a, user, %{markdown_body: "Reviewed A"})

    assert {:error, :concurrent_active_plan} =
             Plans.approve_plan(plan_b, user, %{markdown_body: "Reviewed B"})
  end

  test "after the active plan terminates, a new one can be approved",
       %{user: user, project: project, api: api} do
    plan_a = plan_fixture(%{project: project, api: api})
    plan_b = plan_fixture(%{project: project, api: api})

    {:ok, plan_a} = Plans.approve_plan(plan_a, user, %{markdown_body: "Reviewed A"})
    {:ok, plan_a} = Plans.mark_plan_running(plan_a)
    {:ok, _plan_a} = Plans.mark_plan_failed(plan_a, "boom")

    assert {:ok, %{status: "approved"}} =
             Plans.approve_plan(plan_b, user, %{markdown_body: "Reviewed B"})
  end

  test "a stale draft snapshot cannot re-approve a terminal database row",
       %{user: user, project: project, api: api} do
    stale_draft = plan_fixture(%{project: project, api: api})

    {:ok, approved} = Plans.approve_plan(stale_draft, user, %{markdown_body: "Reviewed"})
    {:ok, running} = Plans.mark_plan_running(approved)
    {:ok, done} = Plans.mark_plan_done(running)

    assert {:error, :already_terminal} =
             Plans.approve_plan(stale_draft, user, %{markdown_body: "Reviewed again"})

    assert Plans.get_plan!(done.id).status == "done"
  end
end
