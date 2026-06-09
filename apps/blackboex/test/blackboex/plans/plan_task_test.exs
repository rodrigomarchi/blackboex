defmodule Blackboex.Plans.PlanTaskTest do
  use Blackboex.DataCase, async: true

  @moduletag :unit

  alias Blackboex.Plans.PlanTask

  setup [:create_user_and_org, :create_project, :create_api]

  setup %{project: project, api: api} do
    %{plan: plan_fixture(%{project: project, api: api})}
  end

  defp valid_attrs(%{plan: plan}) do
    %{
      plan_id: plan.id,
      order: 0,
      title: "Add validation",
      acceptance_criteria: ["GET /posts rejects invalid payload"]
    }
  end

  describe "changeset/2" do
    test "valid with required fields", ctx do
      assert PlanTask.changeset(%PlanTask{}, valid_attrs(ctx)).valid?
    end

    test "rejects negative order", ctx do
      changeset = PlanTask.changeset(%PlanTask{}, Map.put(valid_attrs(ctx), :order, -1))
      refute changeset.valid?
      assert %{order: [_]} = errors_on(changeset)
    end

    test "requires plan_id, order and title" do
      changeset = PlanTask.changeset(%PlanTask{}, %{})
      refute changeset.valid?

      errors = errors_on(changeset)
      assert Map.has_key?(errors, :plan_id)
      assert Map.has_key?(errors, :order)
      assert Map.has_key?(errors, :title)
    end

    test "unique (plan_id, order)", ctx do
      attrs = valid_attrs(ctx)

      assert {:ok, _first} =
               %PlanTask{}
               |> PlanTask.changeset(attrs)
               |> Repo.insert()

      assert {:error, changeset} =
               %PlanTask{}
               |> PlanTask.changeset(attrs)
               |> Repo.insert()

      assert %{plan_id: [_]} = Map.take(errors_on(changeset), [:plan_id])
    end
  end

  describe "fixture sanity" do
    test "plan_task_fixture inserts and auto-increments order", %{plan: plan} do
      first = plan_task_fixture(%{plan: plan})
      second = plan_task_fixture(%{plan: plan})

      assert first.id
      assert second.order == first.order + 1
    end
  end
end
