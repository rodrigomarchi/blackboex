# AGENTS.md — Flows Context

Facade: `Blackboex.Flows` (`flows.ex`). All web/worker code calls through this facade. Direct sub-module access is forbidden.

## Schema

| Module | Purpose | File |
|--------|---------|------|
| `Flows.Flow` | Ecto schema — name, slug, description, status, definition (JSONB) | `flows/flow.ex` |
| `Flows.FlowVersion` | The flow after each change: `number`, `definition`, `origin` (`created`, `edited`, `ai`, `restored`, `copied`, `sample`), `summary`, `created_by_id` | `flows/flow_version.ex` |

## Query Modules

| Module | Scope | File |
|--------|-------|------|
| `Flows.FlowQueries` | Flow record lookups, list, search | `flows/flow_queries.ex` |
| `Flows.VersionQueries` | Versions of a flow | `flows/version_queries.ex` |

**Rule:** All `Ecto.Query` composition lives in `*Queries` modules. No Repo calls inside queries.

## Public API

| Function | Purpose |
|----------|---------|
| `webhook_path(flow)` | The path of its address. Nobody else builds it |
| `webhook_form(flow, params)` | The input from a form, with the types of the Start fields |
| `webhook_allowed?(flow, headers, raw_body)` | Whether a request has the secret of the flow, or a signature made with it. `Flows.Webhook` knows the formats |
| `webhook_request(method, headers, query)` | What the flow reads in `state["request"]`, without the headers that open something |
| `set_webhook_secret(flow, secret)`, `new_webhook_secret(flow)` | Change the secret. The one before stops working at once |
| `payload_schema(flow)`, `answer_fields(flow)` | The fields that Start asks for, and the ones that each End answers |
| `waits_for_answer?(flow)` | `false` when who calls gets only the id of the execution |
| `set_error_flow(flow, id)` | Chooses the flow of the same project that runs when this one fails. `nil` for none |
| `set_ai_limit(flow, dollars)` | How much its AI steps can cost in a month (`ai_limit_micros`). Empty for no limit |
| `error_flow(flow)` | That flow, or `nil` |
| `create_flow(attrs)` | Create a new flow |
| `list_flows(org_id)` | List all flows for an org, ordered by inserted_at DESC |
| `list_flows(org_id, opts)` | List with search filter |
| `list_flows_for_project(project_id)` | List flows for a project, ordered by inserted_at DESC |
| `list_for_project(project_id, opts \\ [])` | List flows for a project ordered by name ASC; accepts `:limit` opt (default 50) |
| `get_flow(org_id, flow_id)` | Get by org + id (IDOR-safe) |
| `get_for_org(org_id, flow_id)` | Org-scoped fetch by id; returns `nil` when not found or cross-org |
| `get_flow_by_public_ref(org_id, project_id, slug)` | Resolves the canonical public webhook reference |
| `update_flow(flow, attrs, meta \\ %{})` | Update name/description/status. A new definition makes a version |
| `move_flow(flow, new_project_id)` | Moves it to another project of the organization. `{:error, :forbidden}` across organizations, and `{:error, :connected}` when it uses other things of its project or another flow uses it |
| `update_definition(flow, definition, meta \\ %{})` | Save the graph. An active flow only takes one that can run (`Check.run/1`): the error of `:definition` has `validation: :active`. `meta` says who and why: `:origin`, `:summary`, `:user_id` |
| `list_versions(flow)`, `get_version(flow, number)` | The versions, the last one first |
| `version_number(flow, definition)` | The version with that definition, or `nil` |
| `restore_version(flow, number, user_id)` | Goes back. It makes a new version, so nothing is lost |
| `changes(before, later)` | What is different between two definitions (`Flows.Changes`): `steps`, `connections`, `moved` |
| `delete_flow(flow)` | Delete flow |

## Status Machine

`draft` → `active` → `archived`

## Key Invariants

- **Every change of the definition is a version**: `Flows.Versions.save/2` writes the flow and the version in one transaction. Nothing else may write `definition`
- **Organization scoping**: Always use `org_id` in lookups — never expose cross-org data
- **Slug uniqueness**: Per project, auto-generated from name
- **Definition as opaque JSONB**: Server does not validate Drawflow internal structure
- **Tenant coherence (DB-enforced)**: `flow.organization_id` must equal its project's `organization_id` — composite FK `(project_id, organization_id) → projects(id, organization_id)` (`flows_project_id_fkey`, `match: :full`). `changeset/2` declares `foreign_key_constraint(:project_id)` so violations return `{:error, changeset}`. Locked by `Blackboex.Tenancy.CompositeTenantFkTest`.
- **Status CHECK (DB backstop)**: `flows_status_check` mirrors `@valid_statuses` (`draft`/`active`/`archived`) alongside `validate_inclusion/3`; a raw out-of-range write raises `Ecto.ConstraintError` (`type: :check`). Locked by `Blackboex.Tenancy.EnumCheckConstraintsTest`.


## Web Layer

| LiveView | Route | Purpose |
|----------|-------|---------|
| `FlowLive.Index` | `/flows` | The list of flows |
| `FlowLive.Edit` | `/flows/:id/edit` | Full-screen Drawflow editor with node palette |

## JS Integration

- `DrawflowEditor` hook in `assets/js/hooks/drawflow_editor.js`
- Drawflow vendored in `assets/vendor/drawflow.min.{js,css}`
- Communication: `export_definition` (server→client), `save_definition` (client→server)
- Canvas element uses `phx-update="ignore"` to prevent LiveView DOM interference

## Copies

A **package** (`Flows.Package`) is a flow with all that it needs and without ids: everything is named by
its slug, which is the identity of a thing in every project. The file, another project and the templates
use the same one.

| Function | What it does |
|---|---|
| `references(flow)` | `{kind, id}` of what its steps use: `flow`, `table`, `knowledge`, `api` (`Flows.References`) |
| `users_of(project_id, reference)` | The flows that use something |
| `duplicate_flow(flow, name, user_id)` | A draft in the same project, that shares tables and sub-flows |
| `pack(flow)` | The package, without secrets (`Flows.Secrets`) |
| `encode_package(package)`, `decode_package(content)` | The JSON file. The error is a text for people |
| `plan_transfer(package, project)` | `%Transfer{items, missing}`: each item is `:create`, `:update`, `:same` or `:conflict` |
| `transfer(plan, user_id, from)` | Does exactly the plan, or nothing: `{:error, :changed}` when it is no longer true |
| `bring(definition, needs, project, user_id)` | Creates what a template needs, and gives its definition with ids |

- A new kind of step that points to something of the project goes in `References.@steps`, and its kind in
  `Package` and `Transfer`. A new field of a step that can hold a secret goes in `Secrets`.
- A transfer only adds: no column, row or flow is deleted.

## Templates

A template can have `needs: %{tables: [...], flows: [...]}`, with the shape of a package, and its
definition names them by slug. See `WebhookIdempotent` and `SubFlowOrchestrator`.


| Module | ID | Description |
|--------|----|-------------|
| `Samples.FlowTemplates.HelloWorld` | `hello_world` | Contact Router — 3-branch flow (email/phone/error) |
| `Samples.FlowTemplates.Notification` | `notification` | Simple sub-flow: start → format → end |
| `Samples.FlowTemplates.AllNodesDemo` | `all_nodes_demo` | Many kinds of step in one flow |
| `Samples.FlowTemplates.SubFlowOrchestrator` | `sub_flow_orchestrator` | Two sub-flows, that come with it |
| `Samples.FlowTemplates.WebhookIdempotent` | `webhook_idempotent` | A table, that comes with it |
| `Samples.FlowTemplates.FailureAlert` | `failure_alert` | The error flow of Advanced Features: prepares a message about the failure |

Registry: `Flows.Templates` — `list/0`, `get/1`, `list_by_category/0`

`Flows.Templates` is a compatibility facade over `Blackboex.Samples.Manifest`.
Add or update Flow sample payloads in `Blackboex.Samples.FlowTemplates.*` and register them through `Blackboex.Samples.Flow`.
Managed sample workspace Flows store `sample_uuid` and `sample_manifest_version`; manual template-created Flows do not.

## Browser E2E Coverage

Playwright specs under `e2e/tests/flows/` are tagged `@feature:flows` and cover
the editor as a user-facing feature: template creation, blank-flow creation from
scratch, palette and JSON preview, UI execution, webhook execution, halted
webhook waits, failed executions, invalid run input, and persisted edits for
all 15 supported editor node types (`start`, `elixir_code`, `condition`, `end`,
`http_request`, `delay`, `sub_flow`, `for_each`, `webhook_wait`, `fail`,
`debug`, `ai`, `approval`, `table`, `knowledge`).

## Fixtures

- `FlowsFixtures.flow_fixture/1` — creates flow with user + org
- `FlowsFixtures.flow_from_template_fixture/1` — creates flow from template
- Named setups: `:create_flow`, `:create_org_and_flow`
