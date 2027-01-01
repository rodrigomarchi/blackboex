# AGENTS.md — History Context

What happened in a project, and for how long it stays. Facade: `Blackboex.History` (`history.ex`).

| Module | Role |
|--------|------|
| `HistoryQueries` | The kinds of history, and which ones of each kind ended before a time |
| `Workers.HistoryWorker` | Calls `prune/1` each hour |

| Kind | Table | Kept in any case |
|------|-------|------------------|
| `flow_executions` | `flow_executions`, with its nodes, steps and approvals | Pending, running or waiting, itself or a sub-flow |
| `invocation_logs` | Calls of APIs | |
| `test_requests` | Requests of the Run tab of an API | |
| `quality_runs` | `quality_runs`, with the results. The cases stay | Running |
| `agent_runs` | `agent_runs`, with its events | Running, with a proposal to review, or with a plan that did not end |

## Public API

| Function | Returns | Description |
|----------|---------|-------------|
| `prune(batch \\ 500)` | `:ok` | Deletes what is older than each project keeps, a batch at a time |
| `usage(project_id)` | `%{kind => count}` | How many the project has |
| `count_older(project_id, days)` | `integer` | How many a choice deletes. `nil` days is none |

## Rules

- `Project.history_days` is the only setting: 30, 90, 180 or 365 days, or `nil` to keep everything.
  The default is 90. The project of examples has `nil`, because the guide shows its runs.
- 30 is the minimum, because the screen Usage shows the last 30 days.
- The time counts from the end, not from the start: something that waited for months just ended.
- Answers of forms and conversations of chats are executions, so they go too. Screens must say it.
- A sub-flow goes with the execution that started it, never before.
- `llm_usage` and `api_metric_rollups` stay: they are the numbers of the screens.
- A new table that grows with each use belongs here: add its kind to `HistoryQueries`.
