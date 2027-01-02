# AGENTS.md — Approvals Context

Decisions of people that flows wait for. Facade: `Blackboex.Approvals` (`approvals.ex`).

| Module | Role |
|--------|------|
| `Approval` | Table `approvals`: `title`, `message`, `payload`, `status`, `note`, `expires_at`, `decided_by_id`, `decided_at`, `token` (it has a page), `decided_by_name` (a visitor decided) |
| `ApprovalQueries` | Queries |

Two things ask for an approval: the `approval` node, and a tool of the `ai` node that needs a
person first. The second one also has a `node_step_id`.

`status`: `pending`, `approved`, `rejected`, `expired` (nobody decided in time) or `cancelled`
(the flow ended by another path).

## Public API

| Function | Returns | Description |
|----------|---------|-------------|
| `list_pending(project_id)` | `[Approval.t()]` | Oldest first |
| `count_pending(project_id)` | integer | The number in the menu |
| `list_closed(project_id)` | `[Approval.t()]` | The last 50 decided or expired |
| `get(project_id, id)` | `Approval.t() \| nil` | With its flow and who decided |
| `get_by_token(token)` | `Approval.t() \| nil` | The one of a page, with its organization |
| `page_url(approval)` | `String.t() \| nil` | The address of its page |
| `link_input(approval)` | map | What the flow that sends the link receives |
| `can_send_link?(flow)` | boolean | If its Start step works with that. The editor only offers these ones |
| `status(approval)` | `String.t()` | The status now: `expired` as soon as the time ends |
| `decided_by(approval)` | `String.t() \| nil` | An email, or the name that a visitor wrote |
| `change_visitor(approval, attrs)` | `Changeset.t()` | The form of the page |
| `request(context, attrs)` | `Approval.t()` | The approval of a node or step. Creates it the first time. `page?: true` gives it a page |
| `decide(approval, user \| :visitor, :approved \| :rejected, attrs)` | `{:ok, _} \| {:error, :already_decided \| changeset}` | Saves the decision and continues the flow |
| `expire_due()` | `:ok` | Closes those whose time ended. `FlowExecutionWorker` calls it each minute |
| `cancel(execution_id)`, `broadcast(project_id)` | `:ok` | When the execution ends |
| `subscribe(project_id)` | `:ok` | Sends `:approvals_changed` |

## Pages for people without an account

`/a/:token` (`PublicLive.Approval`). An `approval` node with `link_flow_id` runs that flow as a
sub-flow, with `title`, `message`, `link`, `expires_at` and `input`, and that flow sends the link.

- The page shows the title and the message. Never show `payload` or the name of the flow there.
- The address always has an end: 72 hours when the step says none.
- `decide/4` with `:visitor` needs a name, and only works with a `token`.
- To open the page changes nothing: programs that read emails open each link.

## Rules

- `request/2` can run many times for the same node: after a retry or a deploy it finds the same
  approval, with its decision.
- `decide/4` saves the decision and enqueues the execution in one transaction, with the execution
  locked. Two people cannot decide the same approval.
- A sub-flow that waits also wakes the flow that called it.
- Who may decide is checked in the web layer (`AuthorizeEvents`, `flow_update`).

**Test fixture:** `approval_fixture/1` (`ApprovalsFixtures`): a flow that waits for a person.
