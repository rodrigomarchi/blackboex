defmodule Blackboex.Plans.PlanTest do
  use Blackboex.DataCase, async: true

  @moduletag :unit

  alias Blackboex.Plans.Plan

  setup [:create_user_and_org, :create_project, :create_api]

  defp valid_attrs(%{project: project, api: api}) do
    %{
      subject_type: :api,
      project_id: project.id,
      api_id: api.id,
      status: "draft",
      title: "Test Plan",
      user_message: "add validation",
      markdown_body: "# Plan\n"
    }
  end

  describe "valid_statuses/0 and subject_types/0" do
    test "returns current lists" do
      assert Plan.valid_statuses() == ~w(draft approved running done failed)
      assert Plan.subject_types() == [:api, :flow, :page, :playground]
    end
  end

  describe "changeset/2" do
    test "valid with required fields", ctx do
      assert Plan.changeset(%Plan{}, valid_attrs(ctx)).valid?
    end

    test "rejects project as a subject type", ctx do
      changeset =
        %Plan{}
        |> Plan.changeset(valid_attrs(ctx) |> Map.put(:subject_type, :project))

      refute changeset.valid?
      assert %{subject_type: [_]} = errors_on(changeset)
    end

    test "rejects unknown status", ctx do
      changeset = Plan.changeset(%Plan{}, Map.put(valid_attrs(ctx), :status, "bogus"))
      refute changeset.valid?
      assert %{status: [_]} = errors_on(changeset)
    end

    test "requires required fields" do
      changeset = Plan.changeset(%Plan{}, %{})
      refute changeset.valid?

      errors = errors_on(changeset)
      assert Map.has_key?(errors, :subject_type)
      assert Map.has_key?(errors, :project_id)
      assert Map.has_key?(errors, :title)
      assert Map.has_key?(errors, :user_message)
      assert Map.has_key?(errors, :markdown_body)
    end

    test "inserts successfully and reads generated subject_id", ctx do
      assert {:ok, plan} =
               %Plan{}
               |> Plan.changeset(valid_attrs(ctx))
               |> Repo.insert()

      assert plan.subject_id == ctx.api.id
      assert plan.status == "draft"
    end
  end

  describe "active uniqueness" do
    test "rejects a second active plan for the same artifact", ctx do
      attrs = valid_attrs(ctx)

      assert {:ok, _first} =
               %Plan{}
               |> Plan.changeset(Map.put(attrs, :status, "approved"))
               |> Repo.insert()

      assert {:error, changeset} =
               %Plan{}
               |> Plan.changeset(Map.put(attrs, :status, "running"))
               |> Repo.insert()

      assert %{subject_id: [_]} = errors_on(changeset)
    end

    test "allows multiple drafts and terminal rows for the same artifact", ctx do
      attrs = valid_attrs(ctx)

      assert {:ok, _} = %Plan{} |> Plan.changeset(attrs) |> Repo.insert()
      assert {:ok, _} = %Plan{} |> Plan.changeset(attrs) |> Repo.insert()

      assert {:ok, _} =
               %Plan{} |> Plan.changeset(Map.put(attrs, :status, "done")) |> Repo.insert()

      assert {:ok, _} =
               %Plan{} |> Plan.changeset(Map.put(attrs, :status, "failed")) |> Repo.insert()
    end
  end

  describe "fixture sanity" do
    test "plan_fixture inserts a draft row", ctx do
      plan = plan_fixture(%{project: ctx.project, api: ctx.api})
      assert plan.id
      assert plan.status == "draft"
      assert plan.subject_type == :api
    end

    test "approved_plan_fixture creates an approved plan with one task", ctx do
      plan = approved_plan_fixture(%{project: ctx.project, api: ctx.api})
      assert plan.status == "approved"
      assert plan.approved_at
      assert [_task] = Blackboex.Plans.list_tasks(plan)
    end
  end
end
