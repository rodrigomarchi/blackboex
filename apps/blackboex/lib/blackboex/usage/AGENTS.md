# AGENTS.md — Usage context

How much the flows and the APIs of some projects work. Read by the screen Usage, the Overview of a
project and the cards of the APIs.

## Public API (`Blackboex.Usage`)

| Function | Returns | Purpose |
|---|---|---|
| `flows/2`, `apis/2` | `report()` | `(project_ids, :day \| :week \| :month)`: `total`, `failed`, `waited`, `average_ms`, `slow_ms` (95% took less), `moments` (each hour of a day, or each day) and `top` (the 10 that worked the most) |
| `of_apis/2` | `%{api_id => api_use()}` | The calls of each API in the last days, for the cards of a list |

## Rules

- The caller gives the projects that the person can enter (`Projects.list_user_projects/2`). Nothing here checks it.
- `UsageQueries.flow_runs/2` and `api_calls/2` select the same columns. A new source of work does the same, and gets
  the whole report.
- The moments are UTC, and an hour or a day without work is there with zeros.
- A run that waited for a person or an event (`waited`) is in the counts, but not in the times: the hours until
  somebody answers say nothing about how fast the flow is.
- The tests of flows do not count (`FlowExecutionQueries.runs/0`).
