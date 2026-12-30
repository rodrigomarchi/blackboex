defmodule Blackboex.FlowSchedulesTest do
  use Blackboex.DataCase, async: true
  use Oban.Testing, repo: Blackboex.Repo

  @moduletag :integration

  alias Blackboex.FlowExecutions
  alias Blackboex.Flows
  alias Blackboex.FlowSchedules
  alias Blackboex.FlowSchedules.FlowSchedule
  alias Blackboex.Workers.FlowExecutionWorker

  setup [:create_user_and_org, :create_flow]

  setup %{flow: flow} do
    {:ok, flow} = flow |> set_definition!(linear_definition()) |> Flows.activate_flow()
    %{flow: flow}
  end

  defp make_due(schedule, seconds_ago) do
    due = DateTime.add(DateTime.utc_now(), -seconds_ago, :second)
    schedule |> Ecto.Changeset.change(next_run_at: due) |> Repo.update!()
  end

  defp tick, do: assert(:ok = perform_job(FlowExecutionWorker, %{}))
  defp executions(flow), do: FlowExecutions.list_executions_for_flow(flow.id)

  defp next(cron, timezone, from) do
    {:ok, expression} = FlowSchedules.parse_cron(cron)
    [next] = FlowSchedules.runs(expression, timezone, from, limit: 1)
    DateTime.truncate(next, :second)
  end

  describe "runs/4" do
    test "uses the time zone" do
      from = ~U[2026-12-29 10:00:00.000000Z]
      assert next("0 9 * * *", "UTC", from) == ~U[2026-12-30 09:00:00Z]
      assert next("0 9 * * *", "America/Sao_Paulo", from) == ~U[2026-12-29 12:00:00Z]
    end

    test "keeps the local time when the clocks change" do
      zone = "America/New_York"
      assert next("0 9 * * *", zone, ~U[2026-03-07 10:00:00.0Z]) == ~U[2026-03-07 14:00:00Z]
      assert next("0 9 * * *", zone, ~U[2026-03-07 15:00:00.0Z]) == ~U[2026-03-08 13:00:00Z]
    end

    test "runs a time that does not exist on that day an hour later" do
      assert next("30 2 * * *", "America/New_York", ~U[2026-03-08 05:00:00.0Z]) ==
               ~U[2026-03-08 07:30:00Z]
    end

    test "stops at the limit or at the end of the period" do
      {:ok, hourly} = FlowSchedules.parse_cron("0 * * * *")
      from = ~U[2026-12-29 10:30:00.000000Z]
      until = DateTime.add(from, 3, :hour)
      assert length(FlowSchedules.runs(hourly, "Asia/Tokyo", from, limit: 10, until: until)) == 3
      assert length(FlowSchedules.runs(hourly, "Asia/Tokyo", from, limit: 2, until: until)) == 2
    end
  end

  describe "create/2 and update/2" do
    test "sets the next run", %{flow: flow} do
      schedule = flow_schedule_fixture(%{flow: flow, cron: "@yearly"})
      assert DateTime.after?(schedule.next_run_at, DateTime.utc_now())

      {:ok, hourly} = FlowSchedules.update(schedule, %{cron: "@hourly"})
      assert DateTime.before?(hourly.next_run_at, schedule.next_run_at)

      {:ok, paused} = FlowSchedules.update(hourly, %{enabled: false})
      assert paused.next_run_at == nil

      {:ok, resumed} = FlowSchedules.update(paused, %{enabled: true})
      assert DateTime.after?(resumed.next_run_at, DateTime.utc_now())
    end

    test "a change of the input does not lose a run that is due", %{flow: flow} do
      schedule = make_due(flow_schedule_fixture(%{flow: flow}), 5)
      {:ok, updated} = FlowSchedules.update(schedule, %{input: %{"a" => 1}})
      assert updated.next_run_at == schedule.next_run_at
    end

    test "rejects what will not run", %{flow: flow} do
      for cron <- ["nope", "* * *", "61 * * * *", "@reboot", "0 0 31 2 *"] do
        assert {:error, changeset} = FlowSchedules.create(flow, %{cron: cron})
        assert [_message] = errors_on(changeset).cron
      end

      attrs = %{cron: "@daily", timezone: "Mars/Base"}
      assert {:error, changeset} = FlowSchedules.create(flow, attrs)
      assert errors_on(changeset).timezone == ["does not exist"]
    end

    test "checks the input with the payload of the flow", %{flow: flow} do
      field = %{"name" => "email", "type" => "string", "required" => true}
      flow = set_definition!(flow, linear_definition([], start: %{"payload_schema" => [field]}))

      assert {:error, changeset} = FlowSchedules.create(flow, %{cron: "@daily"})
      assert [message] = errors_on(changeset).input
      assert message =~ "email"

      attrs = %{cron: "@daily", input: %{"email" => "a@example.com"}}
      assert {:ok, _schedule} = FlowSchedules.create(flow, attrs)
    end
  end

  describe "the job of each minute" do
    test "runs a flow that is due, once", %{flow: flow} do
      schedule = make_due(flow_schedule_fixture(%{flow: flow, input: %{"a" => 1}}), 1)
      tick()
      tick()

      assert [%{schedule_id: id} = execution] = executions(flow)
      assert id == schedule.id
      scheduled_at = DateTime.to_iso8601(schedule.next_run_at)
      assert execution.input == %{"a" => 1, "scheduled_at" => scheduled_at}
      assert DateTime.after?(Repo.reload!(schedule).next_run_at, DateTime.utc_now())

      Oban.drain_queue(queue: :flows)
      assert [%{status: "completed"}] = executions(flow)
    end

    test "runs a flow once when the server was down for many runs", %{flow: flow} do
      make_due(flow_schedule_fixture(%{flow: flow, cron: "* * * * *"}), 3600)
      tick()
      tick()
      assert [_execution] = executions(flow)
    end

    test "a flow that is not active waits for the next time", %{flow: flow} do
      schedule = make_due(flow_schedule_fixture(%{flow: flow}), 1)
      {:ok, _flow} = Flows.deactivate_flow(flow)
      tick()
      assert executions(flow) == []
      assert DateTime.after?(Repo.reload!(schedule).next_run_at, DateTime.utc_now())
    end

    test "does nothing before the time or when paused", %{flow: flow} do
      flow_schedule_fixture(%{flow: flow, cron: "@yearly"})
      flow_schedule_fixture(%{flow: flow, enabled: false})
      tick()
      assert executions(flow) == []
    end
  end

  test "run_now/1 runs without moving the schedule", %{flow: flow} do
    schedule = flow_schedule_fixture(%{flow: flow})
    assert {:ok, %{execution_id: id}} = FlowSchedules.run_now(schedule)
    assert [%{id: ^id}] = executions(flow)
    assert Repo.reload!(schedule).next_run_at == schedule.next_run_at
  end

  test "recent_runs/2 has the last runs of each schedule", %{flow: flow} do
    [one, two] = for _ <- 1..2, do: flow_schedule_fixture(%{flow: flow})
    for _ <- 1..3, do: FlowSchedules.run_now(one)
    {:ok, %{execution_id: id}} = FlowSchedules.run_now(two)

    runs = FlowSchedules.recent_runs([one, two], 2)
    assert length(runs[one.id]) == 2
    assert [%{id: ^id}] = runs[two.id]
  end

  test "a schedule of another project is not found", %{flow: flow} do
    schedule = flow_schedule_fixture(%{flow: flow})
    assert %FlowSchedule{} = FlowSchedules.get(flow.project_id, schedule.id)
    assert FlowSchedules.get(Ecto.UUID.generate(), schedule.id) == nil
    assert FlowSchedules.get(flow.project_id, "nope") == nil
    assert [_schedule] = FlowSchedules.list_for_project(flow.project_id)
    assert [_schedule] = FlowSchedules.list_for_flow(flow.id)
  end
end
