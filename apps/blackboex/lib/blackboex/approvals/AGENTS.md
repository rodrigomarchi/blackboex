# AGENTS.md — Approvals Context

Decisions of people that flows wait for. Facade: `Blackboex.Approvals` (`approvals.ex`).

| Module | Role |
|--------|------|
| `Approval` | Table `approvals`: `title`, `message`, `payload`, `status`, `note`, `expires_at`, `decided_by_id`, `decided_at` |
| `ApprovalQueries` | Queries |

Two things ask for an approval: the `approval` node, and a tool of the `ai` node that needs a
person first. The second one also has a `node_step_id`.

`status`: `pending`, `approved`, `rejected`, `expired` (nobody decided in time) or `cancelled`
(the flow ended by another path).

## Public API

| Function | Returns | Description |
|----------|---------|-------------|
| `list_pending(project_id)`, `count_pending(project_id)` | `[Approval.t()]`, `integer` | Oldest first |
| `list_closed(project_id)` | `[Approval.t()]` | The last 50 decided or expired |
| `get(project_id, id)` | `Approval.t() \| nil` | With its flow and who decided |
| `request(context, attrs)` | `Approval.t()` | The approval of a node or step. Creates it the first time |
| `decide(approval, user, :approved \| :rejected, attrs)` | `{:ok, _} \| {:error, :already_decided \| changeset}` | Saves the decision and continues the flow |
| `expire_due()` | `:ok` | Closes those whose time ended. `FlowExecutionWorker` calls it each minute |
| `cancel(execution_id)`, `broadcast(project_id)` | `:ok` | When the execution ends |
| `subscribe(project_id)` | `:ok` | Sends `:approvals_changed` |

## Rules

- `request/2` can run many times for the same node: after a retry or a deploy it finds the same
  approval, with its decision.
- `decide/4` saves the decision and enqueues the execution in one transaction, with the execution
  locked. Two people cannot decide the same approval.
- A sub-flow that waits also wakes the flow that called it.
- Who may decide is checked in the web layer (`AuthorizeEvents`, `flow_update`).

**Test fixture:** `approval_fixture/1` (`ApprovalsFixtures`): a flow that waits for a person.
