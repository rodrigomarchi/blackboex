# AGENTS.md — Audit Context

The activity of an organization: who did what, and when. Facade: `Blackboex.Audit` (`audit.ex`).

| Module | Role |
|--------|------|
| `AuditLog` | Table `audit_logs`. Nobody changes a line. `name` and `detail` are copies, because the thing can go away |
| `Actions` | Everything that can be recorded, in groups, with the words that people read |
| `Thing` | Where a thing is (organization and project) and its name |
| `AuditQueries` | Queries |

## Public API

| Function | Returns | Description |
|----------|---------|-------------|
| `record(result, action, opts)` | the first argument | Goes at the end of a pipe. Takes a struct, `{:ok, struct}` or `{:error, _}`, which records nothing. `:by`, `:name`, `:detail` |
| `track(user_id:, ip_address:)` | `:ok` | Who works in this process. `UserAuth` says it for requests and LiveViews |
| `without(fun)` | what `fun` gives | For what the server makes by itself, such as the examples |
| `list(organization_id, filters, page)`, `counts(organization_id, filters)` | `[AuditLog.t()]`, map | Filters: `:user_id` (or `:server`), `:group`, `:days` |
| `people(organization_id)` | `[User.t()]` | Also who left |
| `export_csv(organization_id, filters, acc, fun)` | `acc` | A part at a time |
| `person(log)`, `words(action)`, `group(action)`, `groups()` | texts and groups | Without a user, `person/1` is the server, or someone without an account when there is an address |
| `prune()` | `:ok` | Deletes what is older than `Organization.activity_days`. `HistoryWorker` calls it |

## How to record something new

1. Add the action and its words in `Actions`. Without that, `record/3` raises, and a test finds it.
2. In the context, after the change: `flow |> Repo.delete() |> Audit.record("flow.deleted")`.
3. When the thing is in another place than its own `organization_id`, or has no `name`, `title` or `email`,
   add a clause in `Thing`.

## Rules

- Only what changes who can come in, what is open, secrets, settings, and what is gone. Not each edit: flows, APIs
  and pages have their own versions.
- Never put a secret in `:name` or `:detail`.
- It is written in the same process, and in the same transaction when there is one. So a change that goes back
  leaves no line.
- A person can be nobody yet, as in a login: then give `by: user`.
- What a person does with their login has no organization. The organizations of the person see it, since the person
  joined. When the person leaves, they do not.
