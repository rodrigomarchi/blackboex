# AGENTS.md — Web App (blackboex_web)

Phoenix web layer. LiveViews, dynamic API routing, components.

**ALL UI = component compositions** — NEVER write inline HTML when a component exists. Read `components/AGENTS.md` before ANY UI work.

Each directory has its own AGENTS.md — **read it before generating code in that area.**

For JavaScript work, read `assets/AGENTS.md` and `assets/js/hooks/AGENTS.md`.
The web asset rule is strict: LiveView hooks only wire DOM/LiveView lifecycle,
while calculations, parsing, payload builders, editor setup, browser adapters,
and persistent state live in `assets/js/lib/**` with Vitest coverage.

## Routing Map

### Public (no auth)
- `GET /` → PageController.home
- `GET /p/:org_slug/:project_slug/:api_slug` → PublicApiController.show (public API page)
- `/f/:token` → `PublicLive.Form` (a form for people), `/c/:token` → `PublicLive.Chat` (a chat), `/a/:token` → `PublicLive.Approval` (a decision that a flow asks); `GET /f/:token/log-in` and `/c/:token/log-in` → `PublicInterfaceController`
- `/embed/f/:token`, `/embed/c/:token` → the same pages inside another site (`:embed`), with no session and the socket `/embed/live`. `GET /embed/:token` → `EmbedController.show`, what `assets/js/embed.js` asks; `GET /embed/:token/site` → an example of a site
- `POST /webhooks/flows/:org_id/:project_id/:flow_slug` → FlowWebhookController.execute
- `GET /webhooks/flows/:org_id/:project_id/:flow_slug/executions/:execution_id` → FlowWebhookController.show_execution
- `POST /webhooks/flows/:org_id/:project_id/:flow_slug/executions/:execution_id/resume/:event_type` → FlowWebhookController.resume

### First-run setup
- `GET /setup` → `SetupLive` (one form: owner account + first organization)
- `GET /setup/finish` → `SetupController.finish` (session hop after setup)
- After setup is complete, all `/setup*` paths return HTTP 404. The `BlackboexWeb.Plugs.RequireSetup` plug (mounted in the `:browser` pipeline) redirects all browser traffic to `/setup` until then.

### Invitations (invite-only registration)
- `GET /invitations/:token` → `InvitationLive.Accept` — replaces the removed public `/users/register` route. New users set a password during accept; existing users are added to the inviting org.

### Dynamic API Routing
- `/api/:org_slug/:project_slug/:api_slug/*` → forward to `DynamicApiRouter`
  - Pipeline: resolve → rate limit per IP and API → ApiAuth → rate limit per key → Sandbox
  - On-demand compilation from DB if not in Registry

### Organization (`live_session :org_scoped`, prefix `/orgs/:org_slug`)
- `/` → `PageController.organization`, which goes to `/projects`
- `/usage`, `/usage/{apis,spending}` → `UsageLive`, of all the projects that the person can enter
- `/settings` → `OrgSettingsLive`
- `/members` → `OrgMemberLive.Index`
- `/activity` → `ActivityLive`, `GET /activity/export` → `ActivityController`: who did what, for owners and admins
- `/projects` → `ProjectLive.Index`; `/projects/new` → `StartLive`
- `GET /guide?screen=/tables` → `GuideController`: the page of the guide that explains a screen

### Project (`live_session :project_scoped`, prefix `/orgs/:org_slug/projects/:project_slug`)
- `/` → `ProjectLive.Overview`: what needs a person, what runs next, how much it works and what is inside
- `/usage`, `/usage/{apis,spending}` → `UsageLive`: flows, APIs and what AI cost
- `/settings` → `ProjectSettingsLive`; `/settings/{members,env-vars,integrations}` → `ProjectMemberLive.Index`, `ProjectLive.EnvVars`, `ProjectLive.LlmIntegrations`
- `/apis`, `/flows`, `/pages`, `/playgrounds` → `ApiLive.Index`, `FlowLive.Index`, `PageLive.Index`, `PlaygroundLive.Index`
- `/approvals` → `ApprovalLive.Index`: what flows ask people to decide
- `/schedules` → `ScheduleLive.Index`; `/schedules/new?flow=&cron=`, `/schedules/:id/edit` → `ScheduleLive.Edit`
- `/forms`, `/chats` → `InterfaceLive.Index`; `/forms/:id`, `/chats/:id` → `InterfaceLive.Edit`; `/forms/:id/answers` → `InterfaceLive.Answers`; `/chats/:id/conversations` → `InterfaceLive.Conversations`
- `/tables` → `TableLive.Index`; `/tables/new/:from`, `/tables/:id/columns` → `TableLive.Edit`; `/tables/:id` → `TableLive.Show`; `GET /tables/:id/export` → `TableController`
- `/knowledge` → `KnowledgeLive.Index`; `/knowledge/new/:from`, `/knowledge/:id/settings` → `KnowledgeLive.Edit`; `/knowledge/:id` → `KnowledgeLive.Show`
- `/{flows,apis,playgrounds,pages,forms,chats,tables,knowledge}/new` → `StartLive`: the ways to start a thing. `/new/:from` makes it from one of them with a name. The tables and the collections have their own screen there
- `/files` → `FileLive.Index`. Outside of the project: `GET /files/:id` and `GET /d/:token` → `FileController`
- `/pages/:page_slug` → `PageLive.Show`: a page of the guide, to read. Other pages go to the editor
- `/settings/api-keys`, `/settings/api-keys/:id` → `ProjectLive.ApiKeys`, `ProjectLive.ApiKeyShow`
- `/apis/:api_slug/edit/{chat,validation,run,metrics,publish,info}` → `ApiLive.Edit.*`
- `/pages/:page_slug/edit`, `/playgrounds/:playground_slug/edit`, `/flows/:id/edit` → `PageLive.Edit`, `PlaygroundLive.Edit`, `FlowLive.Edit`

### Users
- `GET /users/log-in` → `UserLive.Login`; `GET /users/log-in/:token` → `UserLive.Confirmation` (magic link)
- `GET /users/settings`, `GET /users/settings/confirm-email/:token` → `UserLive.Settings`
- `GET /users/log-in/code` → `UserLive.LoginCode`; `GET /users/settings/two-steps` → `UserLive.TwoSteps`
- `POST /users/log-in/code` → `UserSessionController.check_code`
- `POST /users/log-in`, `DELETE /users/log-out`, `POST /users/update-password` → `UserSessionController`

### Development only
- `/dev/dashboard`, `/dev/mailbox`, `/showcase` (component showcase)

## Auth Flow

```
Login → UserSessionController.create → UserAuth.log_in_user/3
  → with the login in two steps: the session keeps who is waiting, /users/log-in/code asks for the code,
    and UserSessionController.check_code → UserAuth.finish_log_in/3
  → generate_user_session_token → store in session + optional remember-me (14d)
  → per-request: UserAuth.fetch_current_scope_for_user plug, which also tells Audit.track/1 who it is
  → builds Scope = %{user, organization, membership}
  → LiveView: on_mount :mount_current_scope, :require_authenticated
  → SetOrganizationFromUrl / SetProjectFromUrl hooks load org and project from the URL
  → after login: LastVisited.resolve/1 picks the project, or the list of projects
  → Token reissue every 7 days
```

## Pipelines & Plugs

| Plug | Purpose |
|------|---------|
| `UserAuth` | Session/token management, on_mount hooks |
| `SetOrganizationFromUrl`, `SetProjectFromUrl` | Load org and project from the URL slugs and check access |
| `DynamicApiRouter` | Resolves compiled module, executes in sandbox |
| `DraftAccess` | Who can call an API that is not published |
| `ApiAuth` | API key verification (`Authorization: Bearer` or `X-API-Key`) |
| `RateLimiter` | Per-IP, per-API and per-key limits for dynamic APIs |
| `TraceContext` | Adds the OpenTelemetry trace ID to Logger metadata |
| `ScriptNonce` | Lets inline scripts of the development tools run with a nonce |
| `RequireSetup` | Mounted in `:browser` pipeline. Redirects to `/setup` until first-run setup is complete; 404s `/setup*` afterwards. |
| `ReadBody` | `Plug.Parsers`, with errors in JSON for webhooks and APIs |
| `CacheBodyReader` | Keeps the raw body, used to log the request size |
| `EmbedSites` | Which other sites can show a form or a chat (`frame-ancestors`) |
| `HealthCheck` | Health check endpoint (bypass before router) |
| `ApiDocsPlug` | Serves Swagger/OpenAPI docs for published APIs |

## Rate Limiting

Login: an address waits after 20 wrong passwords in 15 minutes.

Published APIs, enforced in `DynamicApiRouter`:
1. **Per IP:** 100 req/min, before auth
2. **Per API (global):** 1000 req/min across all keys, before auth
3. **Per API key:** `api_key.rate_limit`, default 60 req/min, after auth

Compiled but unpublished APIs: 20 req/min per IP, and only for users with access to the project (`DraftAccess`).

Backend: `RateLimiterBackend` (ETS-based GenServer, cleanup every 10 min)

## Content Security Policy

`router.ex` sends a policy that allows only scripts of this server, with no inline scripts or
`on*=` attributes. Use `phx-*`, `JS` commands or a hook. The Swagger page has its own bundle
(`assets/js/api_docs.js`) and policy (`ApiDocsPlug`).

Only this server can show its pages in a frame. The exception is `/embed/*`, which also accepts the
`sites` of the form or the chat (`EmbedSites`). These pages have no session, so nobody can use them
to act as a person who is logged in. Never put a page that needs a login there.

## LiveView Patterns

### Thin LiveViews
All business logic MUST be in domain contexts. LiveViews only:
- Mount: load data via context facade
- Handle events: call context function, update assigns
- Handle info: receive PubSub/Task results, update assigns

### Async Work
```elixir
# CORRECT — non-blocking
task = Task.async(fn -> heavy_work() end)
socket = assign(socket, loading: true, task_ref: task.ref)

# handle_info({ref, result}, socket) — success
# handle_info({:DOWN, ref, ...}, socket) — crash

# WRONG — blocks LiveView process
send(self(), :do_heavy_work)
```

### PubSub Subscriptions
```elixir
alias BlackboexWeb.Helpers.AgentChat

# In mount, BEFORE reading anything else: subscribe first, read after. In the other order, what
# happens in between is lost. It returns the id of the run that is working now, or nil.
active_run_id = AgentChat.follow(socket, :api, api.id)

# Receive in handle_info, and check AgentChat.current_run?(socket, run_id)
def handle_info({:agent_run_completed, %{run_id: run_id, result: result}}, socket), do: ...
def handle_info({:agent_run_failed, %{run_id: run_id, reason: reason}}, socket), do: ...
```

## Components

| Component | Purpose |
|-----------|---------|
| `ChatPanel` | Agent chat in the API editor |
| `AgentChat` | Agent chat in the flow, page and playground editors |
| `ArtifactReviewBar` | Accept or reject a pending agent draft |
| `RequestBuilder` | Live form for API testing (params/headers/body/auth) |
| `ResponseViewer` | API response display with syntax highlighting |
| `Toolbar` | API editor header: name, status, version |
| `ValidationDashboard` | Validation errors dashboard in editor |
| `StatusBar` | Editor status bar (compilation state, errors) |
| `RightPanel` | Right sidebar panel |
| `BottomPanel` | Bottom panel (logs/output) |
| `Charts` | Server-side SVG charts (zero JS) |
| `Logo` | Logo component |

**Base:** shadcn-style components in `ui/` directory (helpers: `BlackboexWeb.ComponentHelpers`, imported by `use BlackboexWeb.Component`) (button, input, label, card, badge, avatar, separator, dropdown_menu, sheet, sidebar, tabs, tooltip, skeleton) + TwMerge for Tailwind class merging + Heroicons

## JavaScript Assets

| Area | Purpose |
|------|---------|
| `assets/js/app.js` | User-facing LiveSocket bootstrap; imports every public hook used by the main layout before `LiveSocket` is created |
| `assets/js/hooks/**` | Hook wiring only: DOM listeners, lifecycle, `pushEvent`, `handleEvent` |
| `assets/js/lib/**` | Testable logic for bootstrap, browser adapters, editors, flow, Tiptap, UI helpers |
| `assets/js/lib/bootstrap/typed_values.js` | Keeps what was typed before the LiveView connected, in every form. Do not add a hook or `phx-update="ignore"` for it |
| `assets/test/**` | Vitest/jsdom tests mirroring hooks and libs |

Use `make test.js` for Vitest and `make lint.js` for ESLint plus Prettier checks.

## Layouts

| Layout | Used By |
|--------|---------|
| `app` | Org and project pages, with the menu |
| `auth` | Login, invitation, setup wizard (centered card, minimal chrome) |
| `editor` | API, flow, page and playground editors (full height) |
| `showcase` | Component showcase, development only |

## Infrastructure Modules

| Module | Purpose |
|--------|---------|
| `PromEx` | Prometheus metrics collection and dashboards: Application, BEAM, Phoenix, LiveView, Ecto, Oban, API and LLM metrics |
| `BeamMonitor` | BEAM VM monitoring (process counts, memory, run queues) |
| `RateLimiterBackend` | ETS-based rate limiting backend with periodic cleanup |
| `FileUploads` | Files that a person sends from a LiveView: `allow/4`, `allow_fields/3`, `read/2`, `store_fields/3`, `clear/2`, `cancel/2` |
| `FlowInput` | What a person writes to start a flow by hand, in a case of quality and in a schedule: fields, or JSON without them. `on_mount`, `open/3`, `reopen/2`, `change/2`, `read/3` |
| `FileAccess` | The address of a file: `path/1` for people of the project, `signed_path/2` for public pages, `fetch/3` |
| `UploadToProject` | Saves each piece of a file in the project while it arrives. `FileUploads` uses it |
| `UploadToMemory` | Reads an uploaded file in memory, without a temporary file (CSV of tables) |
| `MultipartForm` | Reads a form with files of a webhook in memory, after the controller knows who sends it |
| `ClientIp` | The address of who is on the other side, also behind a proxy. In the endpoint, for `conn.remote_ip` |
| `TableView` | The search, conditions, order and page in the address of a table, for the screen and for its export |
| `ActivityFilters` | The person, kind and period in the address of the activity |
| `CsvDownload` | Sends a CSV file, a part at a time |
| `QrCode` | `encode/1`: the dark squares of a QR code, up to 230 bytes. `<.qr_code>` draws it |
| `LastVisited` | Chooses the org and project a user lands on after login |
| `PublicURL` | `http?/1`: `force_ssl` (`config/prod.exs`) redirects to HTTPS and sends HSTS only when `APP_URL` is https |
| `Helpers.AgentChat` | Old messages, follow, review, cancel and end of a run, for the chats of all the editors |
| `SetupTokens` | One-time tokens that turn the setup wizard and invitations into a session |

## Gotchas

1. **`@module_attr` in HEEx** — resolves to assigns, NOT module attributes. Hardcode or pass as assign.
2. **handle_event clause grouping** — keep all clauses of same name/arity adjacent. Don't interleave defp.
3. **LiveComponent assigns** — not inherited from parent. Pass every required assign explicitly.
4. **Esbuild umbrella imports** — use NODE_PATH, not relative paths like `../../deps/`.
5. **Organization and project hooks** — must run AFTER `:require_authenticated`, organization first. Check on_mount order in live_session.
