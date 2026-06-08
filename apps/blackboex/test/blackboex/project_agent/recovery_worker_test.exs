defmodule Blackboex.ProjectAgent.RecoveryWorkerTest do
  @moduledoc """
  Unit coverage for the `RecoveryWorker` terminal-resolution logic, with focus
  on the `:partial` child-run status (API budget exhaustion): a partial child
  run carries a real, persisted artifact and broadcasts `:agent_run_completed`,
  so the recovery sweep must treat it as terminal+completed and advance the plan
  — not stall for 15 minutes and then false-fail it.
  """
  use Blackboex.DataCase, async: false
  use Oban.Testing, repo: Blackboex.Repo

  alias Blackboex.AgentConversations
  alias Blackboex.Plans
  alias Blackboex.ProjectAgent.RecoveryWorker

  setup [:create_user_and_org, :create_project]

  defp running_task_for_child_run(ctx, run_status) do
    # A fresh project per call: `plans_one_active_per_project_idx` allows only
    # one active plan per project, so each scenario gets its own project.
    project = project_fixture(%{user: ctx.user, org: ctx.org})
    api = api_fixture(%{user: ctx.user, org: ctx.org, project: project})

    run =
      agent_run_fixture(%{
        api: api,
        user: ctx.user,
        run_type: :generation,
        status: run_status
      })

    plan = plan_fixture(%{project: project, user: ctx.user, status: "running"})

    task =
      plan_task_fixture(%{
        plan: plan,
        artifact_type: "api",
        action: "create",
        order: 0,
        status: "pending"
      })

    {:ok, running} = Plans.mark_task_running(task, run.id)
    %{run: run, plan: plan, task: running}
  end

  describe "perform/1 — :partial child run" do
    test "treats a :partial child run as terminal and advances the plan", ctx do
      %{task: task} = running_task_for_child_run(ctx, :partial)

      assert :ok = perform_job(RecoveryWorker, %{})

      assert Plans.get_task!(task.id).status == "done"
    end

    test "still drives :completed and :failed child runs to terminal", ctx do
      %{task: completed_task} = running_task_for_child_run(ctx, :completed)
      assert :ok = perform_job(RecoveryWorker, %{})
      assert Plans.get_task!(completed_task.id).status == "done"

      %{task: failed_task} = running_task_for_child_run(ctx, :failed)
      assert :ok = perform_job(RecoveryWorker, %{})
      assert Plans.get_task!(failed_task.id).status == "failed"
    end

    test "leaves a non-terminal, fresh child run running (no premature fail)", ctx do
      %{task: task} = running_task_for_child_run(ctx, :running)

      assert :ok = perform_job(RecoveryWorker, %{})

      assert Plans.get_task!(task.id).status == "running"
    end
  end

  describe "append_event side effect for :partial" do
    test "a :partial child run appends a task_completed event on the planner run", ctx do
      %{plan: plan, task: task} = running_task_for_child_run(ctx, :partial)

      assert :ok = perform_job(RecoveryWorker, %{})

      events = AgentConversations.list_events(plan.run_id)

      assert Enum.any?(
               events,
               &(&1.event_type == :task_completed and &1.metadata["task_id"] == task.id)
             )
    end
  end
end
