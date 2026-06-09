defmodule Blackboex.Plans.PolymorphicSubjectTest do
  @moduledoc """
  Characterizes the polymorphic-subject generalization of `Plan`/`PlanTask`:
  leaf-subject plans (api/flow/page/playground) alongside the project plan,
  the generated `subject_id`, the subject-match invariant, per-subject active
  uniqueness, and the artifact-vs-step task `kind`.
  """
  use Blackboex.DataCase, async: true

  alias Blackboex.Plans
  alias Blackboex.Plans.Plan
  alias Blackboex.Plans.PlanTask

  setup [:create_user_and_org, :create_project]

  defp leaf_subjects(%{user: user, org: org, project: project}) do
    base = %{user: user, org: org, project: project}

    [
      {:api, api_fixture(base)},
      {:flow, flow_fixture(base)},
      {:page, page_fixture(base)},
      {:playground, playground_fixture(base)}
    ]
  end

  describe "create_draft_plan/3 for a leaf subject" do
    test "persists with subject_type + generated subject_id == artifact id", ctx do
      for {type, artifact} <- leaf_subjects(ctx) do
        subject = %{type: type, id: artifact.id, project_id: artifact.project_id}

        assert {:ok, plan} =
                 Plans.create_draft_plan(subject, ctx.user, %{
                   title: "Plan for #{type}",
                   user_message: "improve the #{type}",
                   markdown_body: "# Plan\n\n- [ ] step\n",
                   tasks: [
                     %{
                       kind: "step",
                       title: "Add validation",
                       acceptance_criteria: ["rejects blanks"]
                     }
                   ]
                 })

        assert plan.subject_type == type
        assert plan.subject_id == artifact.id
        assert plan.project_id == artifact.project_id
        assert [%PlanTask{kind: "step", artifact_type: nil, action: nil}] = Plans.list_tasks(plan)
      end
    end
  end

  describe "subject-match invariant (changeset)" do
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

    test "a project plan carrying an artifact FK is invalid", ctx do
      api = api_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project})

      changeset =
        Plan.changeset(%Plan{}, %{
          subject_type: :project,
          project_id: ctx.project.id,
          api_id: api.id,
          status: "draft",
          title: "x",
          user_message: "x",
          markdown_body: "x"
        })

      refute changeset.valid?
      assert %{api_id: [_]} = errors_on(changeset)
    end
  end

  describe "one active plan per subject (not per project)" do
    test "a project plan and an api plan for the same project coexist when active", ctx do
      api = api_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project})

      project_plan =
        plan_fixture(%{project: ctx.project, status: "approved", approved_at: DateTime.utc_now()})

      api_plan =
        plan_fixture(%{
          subject: %{type: :api, id: api.id, project_id: ctx.project.id},
          status: "approved",
          approved_at: DateTime.utc_now()
        })

      assert project_plan.status == "approved"
      assert api_plan.status == "approved"
      assert %{id: pid} = Plans.get_active_plan(%{type: :project, id: ctx.project.id})
      assert pid == project_plan.id
      assert %{id: aid} = Plans.get_active_plan(%{type: :api, id: api.id})
      assert aid == api_plan.id
    end

    test "a second active plan for the same artifact is rejected", ctx do
      api = api_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project})
      subject = %{type: :api, id: api.id, project_id: ctx.project.id}

      _first =
        plan_fixture(%{subject: subject, status: "approved", approved_at: DateTime.utc_now()})

      assert {:error, changeset} =
               %Plan{}
               |> Plan.changeset(%{
                 subject_type: :api,
                 project_id: ctx.project.id,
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

  describe "PlanTask kind invariant" do
    setup ctx do
      %{plan: plan_fixture(%{project: ctx.project})}
    end

    test "an artifact task requires artifact_type + action", %{plan: plan} do
      changeset =
        PlanTask.changeset(%PlanTask{}, %{
          plan_id: plan.id,
          order: 0,
          kind: "artifact",
          title: "do it",
          status: "pending"
        })

      refute changeset.valid?
      errors = errors_on(changeset)
      assert Map.has_key?(errors, :artifact_type)
      assert Map.has_key?(errors, :action)
    end

    test "a step task must not carry artifact_type/action", %{plan: plan} do
      changeset =
        PlanTask.changeset(%PlanTask{}, %{
          plan_id: plan.id,
          order: 0,
          kind: "step",
          artifact_type: "api",
          title: "do it",
          status: "pending"
        })

      refute changeset.valid?
      assert %{artifact_type: [_]} = errors_on(changeset)
    end

    test "a valid step task persists", %{plan: plan} do
      assert {:ok, %PlanTask{kind: "step"}} =
               %PlanTask{}
               |> PlanTask.changeset(%{
                 plan_id: plan.id,
                 order: 0,
                 kind: "step",
                 title: "Add validation",
                 acceptance_criteria: ["rejects blanks"],
                 status: "pending"
               })
               |> Repo.insert()
    end
  end

  describe "DB-level CHECK backstops (raw SQL)" do
    test "plans_subject_match rejects an api plan with no api_id", %{project: project} do
      assert {:error, %Postgrex.Error{postgres: %{constraint: "plans_subject_match"}}} =
               Repo.query(insert_plan_sql(), [
                 dump(Ecto.UUID.generate()),
                 "api",
                 dump(project.id),
                 nil
               ])
    end

    test "plans_subject_match rejects a project plan that sets api_id", ctx do
      api = api_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project})

      assert {:error, %Postgrex.Error{postgres: %{constraint: "plans_subject_match"}}} =
               Repo.query(insert_plan_sql(), [
                 dump(Ecto.UUID.generate()),
                 "project",
                 dump(ctx.project.id),
                 dump(api.id)
               ])
    end
  end

  defp dump(uuid), do: Ecto.UUID.dump!(uuid)

  defp insert_plan_sql do
    """
    INSERT INTO plans
      (id, subject_type, project_id, api_id, status, title, user_message, markdown_body,
       model_tier_caps, inserted_at, updated_at)
    VALUES ($1, $2, $3, $4, 'draft', 't', 'm', 'b', '{}', now(), now())
    RETURNING id
    """
  end
end
