# AGENTS.md — Plugs

Custom Plug middleware for the `blackboex_web` application.

## Overview

The plug stack is split across two layers:

1. **Endpoint plugs** (`BlackboexWeb.Endpoint`) — run on every single request before the router, in declaration order. This is where cross-cutting concerns live: health checks, metrics, request ID, trace context, body caching, session handling.

2. **Router pipelines** (`BlackboexWeb.Router`) — named plug pipelines composed per scope. The router selects which pipelines run based on the matched route scope.

3. **Inline plug functions** — `DynamicApiRouter` calls `DraftAccess`, `RateLimiter` and `ApiAuth` as plain functions (not via `plug/2`) so it can short-circuit with structured error tuples rather than halted conns.

All custom plugs live in `BlackboexWeb.Plugs.*`.

---

## Plug Reference

### `BlackboexWeb.Plugs.HealthCheck`

**File:** `health_check.ex`

**Purpose:** Kubernetes-style liveness, readiness, and startup probes. Intercepts three specific paths and short-circuits the rest of the pipeline with `halt/1`. All other paths pass through unchanged.

**Position:** First plug in `BlackboexWeb.Endpoint` — intentionally before metrics, parsers, session, and the router so that probes remain functional even if downstream plugs crash.

**`init/1` options:** None (`opts` is passed through unchanged).

**`call/2` behavior:**

| Path | Checks | 200 when | 503 when |
|---|---|---|--|
| `/health/live` | none | always | never |
| `/health/ready` | database, ETS registry, Oban queue depth | all pass | any fail |
| `/health/startup` | database only | DB reachable | DB unreachable |
| any other path | — | passes through | — |

Readiness sub-checks:
- **database** — `SELECT 1` with a 5 000 ms timeout against `Blackboex.Repo`.
- **registry** — `:ets.info(:api_registry)` must not return `:undefined`.
- **oban_queues** — any queue with more than 100 available jobs is reported as `"backlogged"`.

**Conn assigns added:** none.

**Error responses:** JSON body `{"status":"unavailable","checks":{...}}` with HTTP 503. Encoding errors in `respond/3` fall back to `{"status":"error"}` HTTP 500.

---

### `BlackboexWeb.Plugs.ScriptNonce`

**File:** `script_nonce.ex`

**Purpose:** Adds a nonce to `script-src`, for pages with inline scripts that are not ours: the development tools.

**Conn assigns added:** `script_csp_nonce`.

---

### `BlackboexWeb.Plugs.TraceContext`

**File:** `trace_context.ex`

**Purpose:** Extracts the current OpenTelemetry trace ID from the active span context and injects it into `Logger` metadata as `trace_id`. This correlates application log lines with distributed traces in any OTLP-compatible backend (Honeycomb, Jaeger, Grafana Tempo, etc.).

**Position:** Endpoint, after `Plug.RequestId` and before `Plug.Telemetry`.

**`init/1` options:** None.

**`call/2` behavior:** Reads `OpenTelemetry.Tracer.current_span_ctx()`. If a valid non-zero integer trace ID is present, sets `Logger.metadata(trace_id: <hex_string>)` (32 lower-case hex characters, zero-padded). Any exception during extraction is swallowed silently — the plug never fails a request.

**Conn assigns added:** none (side-effect is Logger metadata only).

**Error responses:** none.

---

### `BlackboexWeb.Plugs.CacheBodyReader`

**File:** `cache_body_reader.ex`

**Purpose:** Custom `body_reader` for `Plug.Parsers`. Intercepts every call to `Plug.Conn.read_body/2` and accumulates chunks into `conn.assigns[:raw_body]` as a list of binaries. `DynamicApiRouter` uses it to log the request body size, which cannot be read again after `Plug.Parsers` consumed the stream.

**Position:** Endpoint, wired as the `body_reader` option of `Plug.Parsers`. Not a standalone `call/2` plug.

```elixir
plug Plug.Parsers,
  parsers: [:urlencoded, :multipart, :json],
  body_reader: {BlackboexWeb.Plugs.CacheBodyReader, :read_body, []},
  ...
```

**`init/1` options:** N/A — not used as a plug directly.

**`read_body/2` behavior:** Delegates to `Plug.Conn.read_body/2` for both `:ok` and `:more` returns. In both cases prepends the received chunk to `conn.assigns[:raw_body]` (or starts a new list if the key is `nil`).

**`get_raw_body/1` helper:** Reassembles the cached chunks in the correct order (`Enum.reverse/1` then `Enum.join/1`). Guards against three shapes of the assign:
- `nil` — returns `""`.
- `list` (normal case) — reverses and joins.
- `binary` (legacy/direct assign) — returns as-is.

**Conn assigns added:** `:raw_body` — list of binary chunks, or `nil` if no body was read.

**Error responses:** none.

**Gotcha:** `conn.assigns[:raw_body]` starts as `nil`, not `[]`. The `update_in` expression uses `&[body | &1 || []]` to handle the `nil` case. If you read `:raw_body` before `Plug.Parsers` runs (i.e., before body parsing), it will be `nil`. Always use `get_raw_body/1` which handles `nil` safely.

---

### `BlackboexWeb.Plugs.AuditContext`

**File:** `audit_context.ex`

**Purpose:** Injects the current authenticated user (actor ID + IP address) into ExAudit's process-level tracking data. Every Ecto changeset audited during the same process will automatically record who made the change.

**Position:** Router pipeline `:audit_context`, used in every authenticated scope.

**`init/1` options:** None.

**`call/2` behavior:** Reads `conn.assigns[:current_scope]`. If the scope has a non-nil `user`, calls `Blackboex.Audit.track(actor_id: ..., ip_address: ...)`. If there is no scope or no user, passes through silently.

**Conn assigns added:** none (side-effect is ExAudit process dictionary only).

**Error responses:** none.

**Dependency:** Must run after a plug that sets `conn.assigns[:current_scope]` (i.e., after `fetch_current_scope_for_user`).

---

### `BlackboexWeb.Plugs.RequireSetup`

**File:** `require_setup.ex`

**Purpose:** Gates browser traffic on first-run setup. Until `Blackboex.Settings.setup_completed?/0` returns `true`, all browser requests are redirected to `/setup`. Once setup is complete, any `/setup*` path returns HTTP 404 so the wizard cannot be re-entered.

**Position:** Last plug of the `:browser` pipeline in the router (after `:fetch_current_scope_for_user`).

**`init/1` options:** None.

**`call/2` behavior:**

| Setup state | Path | Result |
|---|---|---|
| completed | `/setup`, `/setup/...` | HTTP 404, halted |
| completed | anything else | pass-through |
| pending | `/setup`, `/setup/...` | pass-through (wizard reachable) |
| pending | `/api/...`, `/p/...`, `/webhooks/...`, `/assets/...`, `/dev/...` | pass-through (API + assets unaffected) |
| pending | anything else | redirect to `/setup`, halted |

**Conn assigns added:** none.

**Error responses:** redirect to `/setup` (HTTP 302) or HTTP 404 with empty body.

**Dependency:** `Blackboex.Settings.setup_completed?/0` is cached via `:persistent_term` and is safe to call on every request.

---

### `BlackboexWeb.Plugs.SetOrganization`

**File:** `set_organization.ex`

**Purpose:** Loads the active organization and membership onto `conn.assigns[:current_scope]`. Session-based version, for routes without `:org_slug` in the URL.

**Position:** Router pipeline `:set_organization`, which no scope uses today: the legacy flat routes are all LiveViews and use the `BlackboexWeb.Hooks.SetOrganization` hook.

**`init/1` options:** None.

**`call/2` behavior:**
1. If `conn.assigns[:current_scope]` has no user, passes through unchanged.
2. Reads `organization_id` from the session.
3. If a valid org ID is in session: loads the org and verifies the user's membership. On success, updates the scope with `Scope.with_organization/3`.
4. On any failure (missing org, lost membership, nil session key): falls back to the user's first organization (via `Organizations.list_user_organizations/1`). If no orgs exist, passes through without setting an org on the scope.

**Conn assigns modified:** `:current_scope` — the scope struct gains `.organization` and `.membership` fields via `Scope.with_organization/3`.

**Error responses:** none (silent fallback to first org).

---

### `BlackboexWeb.Plugs.SetOrganizationFromUrl` and `BlackboexWeb.Plugs.SetProjectFromUrl`

**Files:** `set_organization_from_url.ex`, `set_project_from_url.ex`

**Purpose:** Load the organization (`:org_slug`) and project (`:project_slug`) from the URL into `conn.assigns[:current_scope]`, checking that the user can access them.

**Position:** Router pipelines `:set_organization_from_url` and `:set_project_from_url`, after `:require_authenticated_user` and before `:audit_context`. LiveViews in the same scopes repeat the check with the hooks of the same name (`hooks/AGENTS.md`).

**Error responses:** HTTP 404 for an unknown slug or an organization the user does not belong to; HTTP 403 for a project the user cannot access.

---

### `BlackboexWeb.Plugs.ApiAuth`

**File:** `api_auth.ex`

**Purpose:** Authenticates inbound requests to published dynamic APIs by verifying an API key. Not a standard `Plug` — it exposes a single public function `authenticate/3` called inline by `DynamicApiRouter`.

**`authenticate/3` signature:**
```elixir
@spec authenticate(Plug.Conn.t(), map(), map()) ::
        {:ok, Plug.Conn.t()} | {:error, :missing_key | :invalid | :revoked | :expired}
```

**Auth skip conditions (either is sufficient):**
- `metadata.requires_auth == false`
- `api.status != "published"` (compiled APIs need no key: `DraftAccess` already checked the user)

**Key extraction precedence (first match wins):**
1. `Authorization: Bearer <key>` header
2. `X-API-Key: <key>` header
3. If neither present — `{:error, :missing_key}`

Note: query-parameter auth (`?api_key=...`) is intentionally not supported.

**On successful key verification:**
- Calls `Keys.touch_last_used/1` to update `last_used_at`.
- Assigns `:api_key` to the conn.

**Conn assigns added:** `:api_key` — the `%Blackboex.Apis.ApiKey{}` struct on success. Not set on failure.

**Error responses** (returned as `{:error, reason}` tuples, translated to HTTP by `DynamicApiRouter`):

| Reason | HTTP | Body |
|---|---|---|
| `:missing_key` | 401 | `{"error":"API key required","hint":"Pass via Authorization: Bearer bb_live_... header"}` |
| `:invalid` | 401 | `{"error":"Invalid API key"}` |
| `:revoked` | 401 | `{"error":"API key has been revoked"}` |
| `:expired` | 401 | `{"error":"API key has expired"}` |

---

### `BlackboexWeb.Plugs.RateLimiter`

**File:** `rate_limiter.ex`

**Purpose:** ETS-backed sliding-window rate limiting for dynamic API requests. Like `ApiAuth`, exposes functions rather than implementing `call/2`. Called inline from `DynamicApiRouter`.

**Backend:** `BlackboexWeb.RateLimiterBackend` (ETS-based, in-process, not distributed).

**Layers for published APIs:**

| Layer | Function | Bucket key | Limit | Window |
|---|---|---|---|---|
| 1. Per IP | `check_rate/2` | `"ip:<ip>"` | 100 req/min | 60 s |
| 2. Per API (global) | `check_rate/2` | `"api:<api_id>"` | 1 000 req/min | 60 s |
| 3. Per API key | `check_key_rate/1` | `"key:<api_key.id>"` | `api_key.rate_limit` or 60 req/min | 60 s |

`check_rate/2` runs before auth. `check_key_rate/1` runs after it, because it needs `conn.assigns.api_key`; without a key it lets the request through. The first denial short-circuits; subsequent layers are not checked.

**Flow webhooks (`check_flow_rate/1`):** `"flow:<flow.id>"`, 300 a minute. `FlowWebhookController` calls it after it checks the secret, so wrong calls do not use the limit of the flow.

**Draft API rate limit (`check_rate_draft/1`):**

| Bucket key | Limit | Window |
|---|---|---|
| `"draft_ip:<ip>"` | 20 req/min | 60 s |

Applied to `compiled` and non-published APIs — IP only, no API-key or global limit.

**Response headers set on allowed requests (layer 1 only):**
- `x-ratelimit-limit: 100`
- `x-ratelimit-remaining: <count>`

**Return values:**
- `{:ok, conn}` — request allowed, proceed.
- `{:error, :rate_limited, retry_after_seconds}` — denied; `DynamicApiRouter` adds `Retry-After: <n>` header and responds HTTP 429 `{"error":"Rate limit exceeded","retry_after":<n>}`.

**Telemetry:** emits `Events.emit_rate_limit_rejected/1` on every denial with `%{type: :ip | :api_key | :global | :draft, key: <value>}`.

---

### `BlackboexWeb.Plugs.DraftAccess`

**File:** `draft_access.ex`

**Purpose:** Only users with access to the project can call an API that is not published. Called inline by `DynamicApiRouter`.

- `allowed?/2` — `true` for published APIs; otherwise the user must be logged in and have access to the project (`Projects.user_has_project_access?/4`).
- `preview/2` — calls the endpoint in the same process, on behalf of a user. The Run tab uses it. The user goes in `conn.private`, which no request from the network can fill.

---

### `BlackboexWeb.Plugs.DynamicApiRouter`

**File:** `dynamic_api_router.ex`

**Purpose:** Core dispatch plug for all `/api/*` requests. Resolves the target compiled module, runs the internal pipeline, executes the module in a sandbox, and logs every invocation.

**Position:** Forwarded to from the `:api` pipeline scope via `forward "/", BlackboexWeb.Plugs.DynamicApiRouter`.

**`init/1` options:** None.

**`call/2` behavior — path dispatch:**

- Tries `[org_slug, project_slug, slug | rest]` first, then the legacy `[org_slug, slug | rest]`. Any other shape returns HTTP 404.
- Doc paths (`docs`, `openapi.json`, `openapi.yaml`) are intercepted before the execution pipeline and served by `ApiDocsPlug`.

**API resolution (`resolve_api/2`):**
1. `Apis.get_callable_api_by_path/1` finds the API: `status in ["compiled", "published"]`, others return 404. When the short path matches several projects, a published API comes first, then the oldest.
2. `DraftAccess` refuses compiled APIs, docs included, with the same 404. This is before any compilation.
3. `Apis.Invocation.load/1` returns the module, from `Apis.Registry`. If it is not loaded, it compiles the source and registers it. Code that does not compile answers HTTP 500.
4. If Registry is shutting down: HTTP 503.

**Internal pipeline (run in order via `with/1`):**

```
resolve → maybe_rate_limit → maybe_authenticate → check_key_rate → execute_module
```

| Step | Published APIs | Draft/Compiled APIs |
|---|---|---|
| `maybe_rate_limit` | per IP and per API (`RateLimiter.check_rate/2`) | IP-only draft limit (`RateLimiter.check_rate_draft/1`) |
| `maybe_authenticate` | `ApiAuth.authenticate/3` | skipped (always `{:ok, conn}`) |
| `check_key_rate` | per key (`RateLimiter.check_key_rate/1`) | no key, passes through |
| `execute_module` | `Apis.Invocation.run/3`: `CodeGen.Sandbox.execute_plug/3` with 30 s timeout | same |

**`execute_module` error responses:**

| Sandbox result | HTTP | Body |
|---|---|---|
| `{:ok, result_conn}` | module's response | — |
| `{:error, :timeout}` | 504 | `{"error":"API execution timed out"}` |
| `{:error, :memory_exceeded}` | 503 | `{"error":"API execution exceeded memory limit"}` |
| `{:error, {:exception, msg}}` | 500 | `{"error":"API execution failed","detail":"<sanitized>"}` |
| `{:error, {:runtime, reason}}` | 500 | `{"error":"API execution failed","detail":"<sanitized>"}` |

Env var values of 8 characters or more are redacted from errors. Error sanitization also strips `Elixir.` prefixes and `Blackboex.DynamicApi.Api_<hash>.` module paths, truncates to 500 characters.

**Post-execution side effects (`Apis.Invocation.log/5`; always run, even on pipeline errors):**
1. `Telemetry.Events.emit_api_request/1` — duration + status code metrics.
2. `Analytics.log_invocation/1` — writes an `InvocationLog` row with method, path, status, duration, body sizes, IP, and optional error message.
**Conn assigns added:** `:api_key` (set by `ApiAuth`, used for invocation log).

---

### `BlackboexWeb.Plugs.ApiDocsPlug`

**File:** `api_docs_plug.ex`

**Purpose:** Serves OpenAPI documentation for published APIs. Exposes three helper functions called directly by `DynamicApiRouter` — not a `call/2` plug.

**Functions:**

| Function | Path suffix | Content-Type | Description |
|---|---|---|---|
| `serve_spec_json/4` | `openapi.json` | `application/json` | OpenAPI 3.x spec as JSON |
| `serve_spec_yaml/4` | `openapi.yaml` | `text/yaml` | OpenAPI 3.x spec as YAML |
| `serve_swagger_ui/4` | `docs` | `text/html` | Swagger UI page (CDN assets from unpkg.com) |

The Swagger UI embeds a hard-coded spec URL of `/api/<org_slug>/<api_slug>/openapi.json`. The base URL for the spec is the public URL of the instance (`APP_URL`).

The `title` attribute in the Swagger UI HTML is escaped with a minimal HTML escaper (`&`, `<`, `>`, `"`) to prevent XSS.

**Conn assigns added:** none (all functions call `halt/1` after sending).

---

## Plug Composition Order

### Endpoint (`BlackboexWeb.Endpoint`) — every request

```
1.  BlackboexWeb.Plugs.HealthCheck          ← short-circuits /health/* paths
2.  BlackboexWeb.PromExPlug                  ← Prometheus /metrics scrape endpoint
3.  Plug.Static                              ← static file serving
4.  [dev only] Phoenix.LiveReloader         ← code hot-reload
5.  [dev only] Phoenix.CodeReloader
6.  [dev only] Phoenix.Ecto.CheckRepoStatus
7.  Phoenix.LiveDashboard.RequestLogger
8.  Plug.RequestId                           ← injects X-Request-Id
9.  BlackboexWeb.Plugs.TraceContext          ← injects trace_id into Logger metadata
10. Plug.Telemetry                           ← emits [:phoenix, :endpoint] events
11. Plug.Parsers (+ CacheBodyReader)         ← parses body; raw body cached in :raw_body
12. Plug.MethodOverride
13. Plug.Head
14. Plug.Session                             ← cookie-based session
15. BlackboexWeb.Router                      ← routes to pipeline + controller/live
```

### Router pipelines

See `router.ex` for pipeline definitions.

---

## How to Add a New Plug

1. Create `apps/blackboex_web/lib/blackboex_web/plugs/<name>.ex` implementing `@behaviour Plug` with `init/1` and `call/2`. Add `@spec` on every public function.
2. Wire it in: endpoint (every request), a `pipeline` block in `Router`, a `pipe_through` list, or inline in `DynamicApiRouter.run_pipeline/5` for structured `{:ok}/{:error}` returns.
3. Order matters: plugs that set assigns must precede plugs that read them (`fetch_current_scope_for_user` before `AuditContext`; `TraceContext` after `Plug.RequestId`).
4. Write tests in `test/blackboex_web/plugs/<name>_test.exs` using `BlackboexWeb.ConnCase`.
5. Run `make lint` — Dialyzer and Credo must be clean before merging.

---

## Gotchas

### CacheBodyReader nil guard

`conn.assigns[:raw_body]` is `nil` before `Plug.Parsers` runs and after requests with no body. Always use the provided `get_raw_body/1` helper — it handles `nil`, list, and binary shapes:

```elixir
# WRONG — crashes on nil
conn.assigns.raw_body |> Enum.join()

# CORRECT
BlackboexWeb.Plugs.CacheBodyReader.get_raw_body(conn)
```

The internal accumulator expression `&[body | &1 || []]` exploits the fact that `nil || []` evaluates to `[]`, prepending the new chunk to an empty list on the first call.

### `fetch_query_params` must be called before reading query params

`DynamicApiRouter` does not call `fetch_query_params/1`. If a sandboxed user module or any plug downstream needs to read `conn.query_params`, it must call `Plug.Conn.fetch_query_params/1` itself. Accessing `conn.query_params` before fetching raises `Plug.Conn.unfetched_error`.

### Remote IP behind a reverse proxy

`conn.remote_ip` is set by Bandit based on the TCP connection source. Behind nginx, a load balancer, or a Kubernetes ingress, this will be the proxy IP — not the end-user's IP. This affects:
- `RateLimiter` — all requests appear to come from the proxy; rate limiting is effectively per-proxy not per-client.
- `AuditContext` — audit logs record the proxy IP.

The endpoint has a comment describing two options to fix this (the `remote_ip` Hex package or an `X-Forwarded-For` plug). Neither is currently wired in — add `RemoteIp` before `TraceContext` in the endpoint if deploying behind a proxy in production.

### ApiAuth is not a Plug module

`BlackboexWeb.Plugs.ApiAuth` does not implement the `Plug` behaviour and has no `call/2`. It cannot be used with `plug BlackboexWeb.Plugs.ApiAuth` in a pipeline. Use it only by calling `ApiAuth.authenticate(conn, api, metadata)` directly.

### Keep the per-key limit after auth

`RateLimiter.check_key_rate/1` reads `conn.assigns[:api_key]`, which only `ApiAuth.authenticate/3` sets. Before auth it would let every request through.

### User modules never touch the real connection

`Sandbox.execute_plug/3` runs the module in another process, against an in-memory response. Bandit rejects a response sent from any process but the request's; `Plug.Test` does not, so changes here must keep `DynamicApiRouterHttpTest` passing.
