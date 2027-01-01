# AGENTS.md — FlowSchedules Context

Flows that run by themselves. Facade: `Blackboex.FlowSchedules` (`flow_schedules.ex`).

| Module | Role |
|--------|------|
| `FlowSchedule` | Table `flow_schedules`: `flow_id`, `cron`, `timezone`, `input`, `enabled`, `next_run_at` |
| `Cadence` | How often it runs, the way people say it. Converts from and to cron, and describes itself |
| `Cron` | Checks expressions and finds their runs. PostgreSQL converts the time zones |
| `FlowScheduleQueries` | Queries |

## Public API

| Function | Returns | Description |
|----------|---------|-------------|
| `list_for_project(project_id)`, `list_for_flow(flow_id)` | `[FlowSchedule.t()]` | The next one to run comes first |
| `upcoming(project_id, count)` | `[FlowSchedule.t()]` | Only the ones that will run, without the paused ones |
| `get(project_id, id)` | `FlowSchedule.t() \| nil` | With its flow |
| `create(flow, attrs)`, `update(schedule, attrs)`, `delete(schedule)` | `{:ok, _} \| {:error, changeset}` | `input` must fit the payload of the flow |
| `change(schedule, attrs)` | `Ecto.Changeset.t()` | |
| `run_now(schedule)` | `{:ok, %{execution_id: id}} \| {:error, _}` | Runs it out of its time |
| `run_due()` | `:ok` | Starts the flows whose time arrived. `FlowExecutionWorker` calls it each minute |
| `recent_runs(schedules, limit)` | `%{schedule_id => [FlowExecution.t()]}` | Newest first |
| `cadence(schedule)` | `Cadence.t()` | |
| `parse_cron(cron)` | `{:ok, expression} \| {:error, message}` | |
| `runs(expression, timezone, from, opts)` | `[DateTime.t()]` | `:limit` and `:until` |
| `on?(expression, date)` | `boolean()` | |
| `to_local(times, timezone)` | `[NaiveDateTime.t()]` | One query for all of them |
| `timezones()`, `timezone?(name)` | | |

## Rules

- `next_run_at` is in UTC, and only an enabled schedule has it.
- `run_due/0` saves the run and the time of the next one in one transaction, with the row locked.
  A run is neither lost nor repeated, also with many servers.
- The runs missed while the server was down count as one.
- A schedule of a flow that is not `active` skips the run and waits for the next.
- The flow gets the `input` of the schedule and `scheduled_at`, the time it was meant to run.
- The execution keeps the `schedule_id`.

**Test fixture:** `flow_schedule_fixture/1` (`FlowsFixtures`).
