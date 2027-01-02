# AGENTS.md — ProjectEnvVars Context

Project-scoped environment variables: encrypted key/value pairs that every runtime of a
project reads. APIs use `env("NAME")`, playgrounds the `env` binding, and flows the `env`
binding or `{{env.NAME}}`. LLM keys are in `llm/AGENTS.md` (Integrations).

## Schema — `ProjectEnvVar`

| Field | Type | Notes |
|-------|------|-------|
| `id` | UUID | |
| `name` | String | `~r/^[a-zA-Z0-9_]+$/`, max 255 |
| `encrypted_value` | `Blackboex.Encrypted.Binary` | AES-256-GCM via `Cloak.Ecto` (`Blackboex.Vault`). Reading the field returns plaintext; writing encrypts on save. |
| `organization_id` | UUID | |
| `project_id` | UUID | |

**Unique indexes**:
- `(project_id, name)` — env vars unique by name within the project.
  The schema reports this constraint on `:name` so duplicate-name errors appear
  in the UI field instead of on hidden project fields.

## Facade — `Blackboex.ProjectEnvVars`

Sub-contexts surfaced via `defdelegate`:

### `ProjectEnvVars.Crud`

| Function | Returns |
|----------|---------|
| `list_env_vars(project_id)` | `[ProjectEnvVar.t()]` |
| `get_env_var(project_id, name)` | `ProjectEnvVar.t()` \| `nil` |
| `get_env_value(project_id, name)` | `{:ok, plaintext}` \| `{:error, :not_found}` |
| `create(attrs)` | `{:ok, struct}` \| `{:error, changeset}` |
| `update(struct, attrs)` | `{:ok, struct}` \| `{:error, changeset}` |
| `delete(struct)` | `{:ok, struct}` \| `{:error, :stale}` |
| `load_runtime_map(project_id)` | `%{String.t() => String.t()}` — single source for runtime injection |

### `ProjectEnvVars.Uses`

| Function | Returns |
|----------|---------|
| `names_in(text_or_definition)` | the names that a code or a definition reads |
| `uses(project_id)` | who reads each name, for the list and for the question before deleting |

## Runtime Injection Contract

| Runtime | Injection point | Exposure to user code |
|---------|-----------------|-----------------------|
| API | `DynamicApiRouter` → `Sandbox.execute_plug/3` (`:env`) | `env("NAME")` in the handler and helper files (see `code_gen/AGENTS.md`) |
| Playground | `Playgrounds.Executor.execute/3` | `env` binding in `Code.eval_quoted` |
| Flow — ElixirCode | `FlowExecutor` context → step bindings | `env` binding alongside `input`, `state` |
| Flow — HttpRequest/etc. | `EnvResolver.resolve/2` (pre-parse) | `{{env.NAME}}` placeholder in strings |

## Security

- Plaintext values **never** appear in audit payloads (only `encrypted_value`).
- Plaintext values **never** appear in HTTP responses (the LiveView masks
  display with `sk-...xxxx`).
- What a person or the AI reads has `{{env.NAME}}` in the place of the value: the history of a flow
  (`FlowExecutions.hide_secrets/1`), the errors of a flow and the output of a playground
  (`EnvResolver.redact_text/2`, for values of 8 bytes or more).
- `System.get_env/1`, `Application.get_env/2` remain **prohibited** by
  `LLM.SecurityConfig` — user code must access env vars via the runtime
  injection path described above.

## Audit Events

| Event | Trigger |
|-------|---------|
| `project_env_var.created` | `Crud.create/1` |
| `project_env_var.updated` | `Crud.update/2` |
| `project_env_var.deleted` | `Crud.delete/1` |

## Gotchas

1. **Encryption at rest**: `Blackboex.Vault` (AES-256-GCM via `Cloak.Ecto`).
   The vault key comes from `CLOAK_KEY` env var in prod (base64-encoded 32
   bytes) and from a static well-known key in dev/test (see `config/config.exs`).
   Rotating the key means prepending a new cipher in `Blackboex.Vault` and
   running `mix cloak.migrate.ecto`.
2. **`load_runtime_map` is fetched per execution** — ETS cache is a future
   optimization, invalidated on CRUD via PubSub.
