# Workers — Oban background job workers

## Overview

`Blackboex.Workers` contains Oban worker modules for background job processing. Workers are thin shells — they load records, delegate to domain contexts or executors, and handle error cases. They must never be renamed (Oban persists module names in the `oban_jobs` table).

## Workers

### `Blackboex.Workers.FlowExecutionWorker` (`lib/blackboex/workers/flow_execution_worker.ex`)

Runs flows in the background.

| Args | When | What it does |
|------|------|--------------|
| `execution_id` | On demand | `FlowExecutor.execute/1` |
| `execution_id`, `timed_out_node` | When a wait times out | Continues the flow without the event |
| none | Each minute (cron) | `FlowExecutor.recover_interrupted/0`, `FlowSchedules.run_due/0` and `Approvals.expire_due/0` |

Queue `:flows`, 3 attempts. A flow that failed returns `{:cancel, message}`: running the job again
would not help. A job that waits is unique for its args.

### `Blackboex.Workers.QualityWorker` (`lib/blackboex/workers/quality_worker.ex`)

Queue `quality` (3), so tests never delay a flow. One job is one case of a run (`Quality.run_case/1`). It
waits and tries again while another process has the execution.

### `Blackboex.Workers.SamplesSyncWorker` (`lib/blackboex/workers/samples_sync_worker.ex`)

Runs `Samples.sync_outdated/0` when the app starts (`@reboot`), so the guide and the examples follow
the installed version. Queue `:analytics`. It does nothing when every project is up to date.

### `Blackboex.Workers.HistoryWorker` (`lib/blackboex/workers/history_worker.ex`)

Runs each hour and deletes the history older than each project keeps, the files that nothing uses, the old
activity, and the logins and invitations that expired. Queue `:analytics`, one attempt, because the next hour does the rest. Only one waits at a time.

### `Blackboex.Workers.KnowledgeWorker` (`lib/blackboex/workers/knowledge_worker.ex`)

| Args | When | What it does |
|------|------|--------------|
| `document_id` | A document is new or changed | `Knowledge.index/1`. A problem of the provider is tried 5 times, and the document says it |
| none | Each 5 minutes (cron) | `Knowledge.index_forgotten/0`: the documents that a deploy or a crash interrupted |

Queue `:knowledge`. A document waits only once, however often its page changes.

## How to Enqueue

```elixir
FlowExecutionWorker.enqueue(execution.id)
```

## Invariants

- Workers are **thin shells** — all business logic lives in domain contexts (`FlowExecutions`, `FlowExecutor`)
- Worker module names must **never be renamed** — Oban persists the module atom in the database
- Workers must be idempotent — `FlowExecutor.execute/1` does nothing for an execution that ended, waits or already runs
- Use `Oban.Testing.assert_enqueued/2` in tests — never call `perform/1` directly in integration tests
- All new workers must be added to this AGENTS.md

## Adding a New Worker

1. Create `lib/blackboex/workers/my_worker.ex` using `use Oban.Worker, queue: :queue_name`
2. Implement `perform/1` with pattern-matched args
3. Add the worker to the Oban config in `config/config.exs` if using a new queue
4. Add the fixture/enqueue pattern to the relevant `*_fixtures.ex` if tests need it
5. Document it in this file
