defmodule Blackboex.Plans.PolymorphicSubjectTest do
  @moduledoc """
  Characterizes artifact-scoped plans: api/flow/page/playground subjects,
  generated `subject_id`, subject-match checks, and per-artifact active
  uniqueness.
  """
  use Blackboex.DataCase, async: true

  alias Blackboex.Plans
  alias Blackboex.Plans.Plan
  alias Blackboex.Plans.PlanTask

  setup [:create_user_and_org, :create_project]

  defp subjects(%{user: user, org: org, project: project}) do
    base = %{user: user, org: org, project: project}

    [
      {:api, api_fixture(base)},
      {:flow, flow_fixture(base)},
      {:page, page_fixture(base)},
      {:playground, playground_fixture(base)}
    ]
  end

  describe "create_draft_plan/3" do
    test "persists each artifact subject with generated subject_id", ctx do
      for {type, artifact} <- subjects(ctx) do
        subject = %{type: type, id: artifact.id, project_id: artifact.project_id}

        assert {:ok, plan} =
                 Plans.create_draft_plan(subject, ctx.user, %{
                   title: "Plan for #{type}",
                   user_message: "improve the #{type}",
                   markdown_body: "# Plan\n",
                   tasks: [
                     %{title: "Add validation", acceptance_criteria: ["rejects blanks"]}
                   ]
                 })

        assert plan.subject_type == type
        assert plan.subject_id == artifact.id
        assert [%PlanTask{title: "Add validation"}] = Repo.preload(plan, :tasks).tasks
      end
    end
  end

  describe "subject-match invariant" do
    test "a leaf plan without its artifact FK is invalid", %{project: project} do
      changeset =
        Plan.changeset(%Plan{}, %{
          subject_type: :api,
          project_id: project.id,
          status: "draft",
          title: "x",
          user_message: "x",
          markdown_body: "x"
        })

      refute changeset.valid?
      assert %{api_id: [_]} = errors_on(changeset)
    end

    test "project is not a valid plan subject", %{project: project} do
      changeset =
        Plan.changeset(%Plan{}, %{
          subject_type: :project,
          project_id: project.id,
          status: "draft",
          title: "x",
          user_message: "x",
          markdown_body: "x"
        })

      refute changeset.valid?
      assert %{subject_type: [_]} = errors_on(changeset)
    end
  end

  describe "active uniqueness" do
    test "second active plan for the same artifact is rejected", ctx do
      api = api_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project})
      subject = %{type: :api, id: api.id, project_id: api.project_id}

      _first =
        plan_fixture(%{subject: subject, status: "approved", approved_at: DateTime.utc_now()})

      assert {:error, changeset} =
               %Plan{}
               |> Plan.changeset(%{
                 subject_type: :api,
                 project_id: api.project_id,
                 api_id: api.id,
                 status: "approved",
                 title: "second",
                 user_message: "x",
                 markdown_body: "x"
               })
               |> Repo.insert()

      assert %{subject_id: [_]} = errors_on(changeset)
    end
  end

  describe "DB-level CHECK backstops" do
    test "plans_subject_match rejects an api plan with no api_id", %{project: project} do
      assert {:error, %Postgrex.Error{postgres: %{constraint: "plans_subject_match"}}} =
               Repo.query(insert_plan_sql(), [
                 dump(Ecto.UUID.generate()),
                 "api",
                 dump(project.id),
                 nil
               ])
    end

    test "plans_subject_match rejects a project plan", %{project: project} do
      assert {:error, %Postgrex.Error{postgres: %{constraint: "plans_subject_match"}}} =
               Repo.query(insert_plan_sql(), [
                 dump(Ecto.UUID.generate()),
                 "project",
                 dump(project.id),
                 nil
               ])
    end
  end

  defp dump(uuid), do: Ecto.UUID.dump!(uuid)

  defp insert_plan_sql do
    """
    INSERT INTO plans
      (id, subject_type, project_id, api_id, status, title, user_message, markdown_body,
       inserted_at, updated_at)
    VALUES ($1, $2, $3, $4, 'draft', 't', 'm', 'b', now(), now())
    RETURNING id
    """
  end
end
