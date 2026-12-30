# AGENTS.md — Interfaces Context

The pages where people start a flow, without knowing that it exists. Facade:
`Blackboex.Interfaces` (`interfaces.ex`).

| Module | Role |
|--------|------|
| `Interface` | Table `interfaces`: `flow_id`, `kind` (`form`), `token`, `title`, `description`, `color`, `access`, `hourly_limit`, `published`, and what is only of a form. A flow has one of each kind |
| `FormField` | Embedded: how a field looks (`label`, `type`, `help`, `hidden`). Its rules come from the flow |
| `FormFields` | Start step → fields of the form, and values of a person → input of the flow |
| `Starters` | Forms that come ready: creates a table, a flow that writes in it, and the form |
| `InterfaceQueries` | Queries |

## Public API

| Function | Returns | Description |
|----------|---------|-------------|
| `list(project_id, kind)`, `get(project_id, kind, id)` | `[Interface.t()]`, `Interface.t() \| nil` | With the flow. Never one of another project |
| `for_flow(flow_id, kind)` | `Interface.t() \| nil` | |
| `change(interface, attrs)`, `update(interface, attrs)`, `delete(interface)` | changeset, `{:ok, _} \| {:error, changeset}` | |
| `create(flow, kind, attrs)` | `{:ok, interface} \| {:error, changeset}` | Returns the one that the flow already has |
| `publish(interface)`, `unpublish(interface)` | `{:ok, interface} \| {:error, reason}` | `publish` also activates the flow. A text says why the flow cannot run |
| `starters()`, `create_from_starter(project, user, id)` | `[map]`, `{:ok, interface} \| {:error, _}` | |
| `fields(form)` | `[FormField.t()]` | What the Start step has now, with the saved looks |
| `get_by_token(token, kind)` | `Interface.t() \| nil` | For the public page: with flow, project and organization |
| `open?(interface)`, `allowed?(interface, user)` | `boolean` | Published with an active flow; who can see it |
| `submit(form, values, user)` | `{:ok, %{execution_id: _}} \| {:error, :closed \| :limit \| {:fields, errors}}` | Starts the flow |
| `result(interface, execution_id)` | `:running \| :waiting \| :failed \| {:done, output}` | For who sent it |
| `list_answers(interface, opts)`, `get_answer(interface, id)`, `answer_values(fields, execution)` | executions, values by name | An answer is an execution of the flow |
| `answer_counts(interfaces, days)` | `%{id => %{total: _, days: _}}` | |

## Rules

- The Start step is the only source of the fields. Nothing about them is copied to the form.
- `submit` checks all again with a lock: published, active flow, who it is and the limit. The page
  can be old.
- The limit counts executions in the database, so it is exact and survives a restart. A page for
  the project has no limit, and its input has `submitted_by`, the email of the person.
- A public page never shows why a flow failed.
- The `token` has 96 random bits and never changes.
- Who may change one is checked in the web layer (`AuthorizeEvents`, `flow_update`).

**Test fixture:** `form_fixture/1` (`InterfacesFixtures`).
