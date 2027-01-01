# AGENTS.md — Apis Context

Facade: `Blackboex.Apis` (`apis.ex`). All web/worker code calls through this facade. Direct sub-module access is forbidden.

## Sub-Contexts

| Module | Purpose | File |
|--------|---------|------|
| `Apis.Files` | File CRUD, upsert, snapshots | `apis/files.ex` |
| `Apis.Code` | The only path that changes the code: compiles it, saves files and version together, and puts it to run | `apis/code.ex` |
| `Apis.FileNames` | Where a file that a person adds goes, its name, and what it starts with | `apis/file_names.ex` |
| `Apis.CodeReport` | What the checks and the tests say about the code (format, style, tests) | `apis/code_report.ex` |
| `Apis.Versions` | Version creation, listing, the published one | `apis/versions.ex` |
| `Apis.Lifecycle` | publish, unpublish, deploy | `apis/lifecycle.ex` |
| `Apis.Creation` | New APIs: empty, from a template, from a generation result | `apis/creation.ex` |
| `Apis.Templates` | Template catalogue | `apis/templates.ex` |
| `Apis.Keys` | API key issuance, verification, revocation | `apis/keys.ex` |
| `Apis.Invocation` | Finds or compiles the code of an API, runs it and records the call | `apis/invocation.ex` |
| `Apis.Analytics` | Invocation metrics | `apis/analytics.ex` |

## Query Modules

| Module | Scope | File |
|--------|-------|------|
| `Apis.ApiQueries` | Api record lookups, list, search | `apis/api_queries.ex` |
| `Apis.FileQueries` | File lookups by api/path/type | `apis/file_queries.ex` |
| `Apis.VersionQueries` | Version lookups, latest | `apis/version_queries.ex` |

**Rule:** All `Ecto.Query` composition lives in `*Queries` modules. Sub-contexts call queries, not inline `from` expressions.

## Sub-Context Dependencies

```
Code       ──→ Files, Versions, CodeReport, Apis.Registry, CodeGen.Compiler
Lifecycle  ──→ Code, ApiQueries, Apis.Registry, CodeGen.Compiler, Audit
Versions   ──→ VersionQueries, FileQueries (snapshots)
Files      ──→ FileQueries
Keys       ──→ Audit
Analytics  ──→ ApiQueries
Templates  ──→ ApiQueries, Files
```

## Lifecycle State Machine

```
draft ──→ compiled ──→ published ──→ compiled  (unpublish)
```

`generation_status` is orthogonal: `generating | complete | error`. Set by `Agent` context, not `Apis`.

**No PubSub in Apis context.** PubSub is driven by the unified `Blackboex.Agents` runtime (`Adapters.Api.PipelineBridge`) on the topic of the API (`Blackboex.Agents.Topics`).

## Key Schemas

| Schema | Table | Notes |
|--------|-------|-------|
| `Api` | `apis` | Core entity. slug auto-generated from name. |
| `ApiKey` | `api_keys` | SHA-256 hash only. Plain key returned once. |
| `ApiVersion` | `api_versions` | Immutable. `file_snapshots` jsonb. |
| `ApiFile` | `api_files` | Virtual filesystem per API |
| `ApiFileRevision` | `api_file_revisions` | Append-only revision history |
| `InvocationLog` | `invocation_logs` | Append-only. No `updated_at`. |
| `MetricRollup` | `api_metric_rollups` | Unique `(api_id, date, hour)` |
| `DataStore.Entry` | `api_data` | KV store. Unique `(api_id, key)`. Upsert. |

## Public API (Facade)

```elixir
# Core CRUD
create_api(map()) :: {:ok, Api.t()} | {:error, Ecto.Changeset.t()}
list_apis(org_id) :: [Api.t()]
list_apis_for_project(project_id) :: [Api.t()]                        # ordered by inserted_at DESC
list_for_project(project_id, opts \\ []) :: [Api.t()]                 # ordered by name ASC; accepts :limit (default 50)
get_api(org_id, api_id) :: Api.t() | nil    # ALWAYS both args — bare id is IDOR
get_for_org(org_id, api_id) :: Api.t() | nil  # org-scoped fetch by id; returns nil when not found or cross-org
update_api(Api.t(), map()) :: {:ok, Api.t()} | {:error, Ecto.Changeset.t()}
move_api(Api.t(), new_project_id) :: {:ok, Api.t()} | {:error, Ecto.Changeset.t() | :forbidden | :connected}  # `:connected` when a flow of its project uses it
save_code(Api.t(), [%{path, content}], opts) :: {:ok, %{api, version, files}} | {:error, {:compilation, [String.t()]} | Ecto.Changeset.t()}  # files that are not in the list stay as they are, the paths in `delete:` go away, and the handler cannot
forget_code(Api.t()) :: :ok  # after its files change outside the agent; the next call compiles them
delete_api(Api.t()) :: {:ok, Api.t()} | {:error, Ecto.Changeset.t()}

# Lifecycle (delegated to Apis.Lifecycle)
publish(Api.t(), Organization.t()) :: {:ok, Api.t()} | {:error, :not_compiled | :org_mismatch | ...}
publish_version(Api.t(), Organization.t(), number, user_id) :: {:ok, Api.t()} | {:error, ...}  # its code comes back as a new version
unpublish(Api.t()) :: {:ok, Api.t()} | {:error, :not_published | ...}

# Versions (delegated to Apis.Versions)
create_version(Api.t(), map()) :: {:ok, ApiVersion.t()} | {:error, Ecto.Changeset.t()}
list_versions(api_id) :: [ApiVersion.t()]
restore_version(Api.t(), number, user_id) :: {:ok, %{api, version, files}} | {:error, :version_not_found | {:compilation, [String.t()]} | ...}
published_version(Api.t()) :: ApiVersion.t() | nil  # nil when the API is not published

# Keys (delegated to Apis.Keys)
create_first_key(Api.t()) :: a key when the API needs one and has none; its text is returned once

# Files (delegated to Apis.Files)
list_files(Api.t()) :: [ApiFile.t()]
get_file(Api.t(), path) :: ApiFile.t() | nil
create_file(Api.t(), map()) :: {:ok, ApiFile.t()} | {:error, Ecto.Changeset.t()}
update_file_content(ApiFile.t(), content, user_id) :: {:ok, ApiFile.t()} | {:error, ...}
upsert_files(Api.t(), [map()], user_id) :: {:ok, [ApiFile.t()]} | {:error, ...}
infer_file_type(path) :: "source" | "test" | "doc"
new_file_path(:source | :test | :doc, name) :: {:ok, path} | {:error, reason}  # "Price Rules" is "/src/price_rules.ex"
renamed_file_path(path, name) :: {:ok, path} | {:error, reason}  # in the same folder
new_file_text(path) :: String.t()  # what a new file starts with

# Calls (delegated to Apis.Invocation, which the public URL also uses)
call(Api.t(), method, path, params) :: {:ok, %{status: integer, body: term}} | {:error, :shutting_down | :compilation_failed}

# Lookup by path: [org_slug, project_slug, api_slug], or [org_slug, api_slug]
get_callable_api_by_path(path) :: Api.t() | nil      # compiled or published
get_public_api_by_path(path) :: Api.t() | nil        # published, with a public page

# Creation (delegated to Apis.Creation)
create_api(attrs) :: {:ok, Api.t()} | {:error, Ecto.Changeset.t() | :forbidden}
create_api_with_files(attrs) :: {:ok, Api.t()} | {:error, ...}
create_api_from_template(attrs, template_id) :: {:ok, Api.t()} | {:error, :template_not_found | ...}
```

`Apis.Templates` is a compatibility facade over `Blackboex.Samples.Manifest`.
Add or update API sample payloads in `Blackboex.Samples.ApiTemplates.*` and register them through `Blackboex.Samples.Api`.
Managed sample workspace APIs store `sample_uuid` and `sample_manifest_version`; manual template-created APIs do not.

Agent runs start in `Blackboex.Agent`, not here.

## Key Modules (Non-Sub-Context)

### `Apis.Registry`
GenServer. ETS-backed O(1) lookups. `lookup/1` bypasses GenServer (direct ETS read). The database finds the API of a path: two projects can have the same slug. Writes go through `GenServer.call`. Recompiles all published APIs on startup from `source_code`.

## Invariants — Never Violate

1. `get_api(org_id, api_id)` — both args required. Bare `api_id` is IDOR.
2. `create_api` checks that the project belongs to the organization. The database keeps slugs unique in a project.
3. Version numbering inside `Ecto.Multi` only.
4. `publish/2` pattern-matches `status: "compiled"`.
5. Order on delete: `Registry.unregister/1` → `Compiler.unload/1` → DB delete.
6. Plain API key returned once. Never log, store, or put in a changeset field.
7. `InvocationLog` is append-only. Never `Repo.update` a log record.
8. API agent output review lives in `Blackboex.ArtifactProposals`; do not add API-specific proposal state back into this context.
9. Code changes only through `save_code/3` or `restore_version/3`, for a person, the AI and a version alike. Code that does not compile changes nothing, and a published API stays published without stopping its calls.
10. `api.organization_id` must equal its project's `organization_id`. Enforced at the app level by `ensure_project_in_org/2` (used by `create_api`/`move_api`) and at the DB level by a composite FK `(project_id, organization_id) → projects(id, organization_id)` (`apis_project_id_fkey`, `match: :full`). `changeset/2` declares `foreign_key_constraint(:project_id)`, so a tenant-incoherent insert returns `{:error, changeset}` instead of raising. Never drop the composite FK back to a plain `project_id` reference. Locked by `Blackboex.Tenancy.CompositeTenantFkTest`.
11. `status`/`method`/`template_type`/`visibility` are guarded by DB CHECK constraints (`apis_status_check`, `apis_method_check`, `apis_template_type_check`, `apis_visibility_check`) mirroring the `@valid_*` lists, in addition to the changeset's `validate_inclusion/3`. A raw write (admin/eval) with an out-of-range value raises `Ecto.ConstraintError` (`type: :check`). Keep the CHECK values in sync with `@valid_*` when adding enum values. Locked by `Blackboex.Tenancy.EnumCheckConstraintsTest`.

## Testing

```elixir
setup :create_org_and_api  # use named setup, not inline

# IDOR regression: always assert
assert Apis.get_api(other_org.id, api.id) == nil
```

Tag publish/unpublish tests with `@tag :capture_log` — Registry operations log.
