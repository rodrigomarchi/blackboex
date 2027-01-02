# Controllers — AGENTS.md

This document covers every controller in `blackboex_web`: what it does, its routes, and gotchas.
Auth flow details live in `accounts/AGENTS.md`. Plug details live in `plugs/AGENTS.md`.

---

## Controllers Overview — When to Use Controllers vs LiveViews

| Use a **Controller** when | Use a **LiveView** when |
|---|---|
| Responding to a non-interactive HTTP request (redirect, static render, file download) | Any page with real-time updates or user interaction |
| Processing a form POST that triggers a one-shot action (login, logout, password update) | Forms that give instant feedback (validation, live search) |
| Handling webhooks or external callbacks | Dashboards, editors |
| Serving public read-only pages with no interactivity | Anything that benefits from PubSub / socket state |
| Returning JSON from a non-API-key-protected endpoint | — |

The golden rule: controllers own **request/response cycles**. LiveViews own **stateful sessions**.

---

## Controllers

### `BlackboexWeb.PageController`

**File:** `controllers/page_controller.ex`

| Action | Method | Path | Auth |
|--------|--------|------|------|
| `home/2` | GET | `/` | None (public) |

Checks `conn.assigns[:current_scope]`. If a logged-in user is present, redirects to the project or organization chosen by `BlackboexWeb.LastVisited.resolve/1`; otherwise redirects to the login page. A user without any organization goes to `/users/settings`.

---

### `BlackboexWeb.PublicInterfaceController`

**File:** `controllers/public_interface_controller.ex`

| Action | Method | Path | Auth |
|--------|--------|------|------|
| `form/2` | GET | `/f/:token/log-in` | None (public) |
| `chat/2` | GET | `/c/:token/log-in` | None (public) |

Sends a person to log in, and back to the form or the chat after.

---

### `BlackboexWeb.EmbedController`

**File:** `controllers/embed_controller.ex`

| Action | Method | Path | Auth |
|--------|--------|------|------|
| `show/2` | GET | `/embed/:token` | None (public) |
| `site/2` | GET | `/embed/:token/site` | None (public) |

`show` gives the kind, title, color and path of an open and public page to `assets/js/embed.js`. The
browser lets only the `sites` of the page read it. `site` is an example of a site that has it.

---

### `BlackboexWeb.GuideController`

**File:** `controllers/guide_controller.ex`

| Action | Method | Path | Auth |
|--------|--------|------|------|
| `show/2` | GET | `/orgs/:org_slug/guide?screen=/tables` | Member of the organization |

Opens the page of the guide that explains a screen, or the first page. Link to it with
`guide_path/2` from `BlackboexWeb.Components.Helpers`. Says so when the Examples project was
deleted or the person cannot see it.

---

### `BlackboexWeb.FileController`

Opens and downloads files. Only images and PDF files open in the browser. Any other is a download,
so a page inside a file never runs here. An address that is wrong or old is a 404.

| Action | Method | Path | Auth |
|--------|--------|------|------|
| `show/2` | GET | `/files/:id` | Who can enter the project, or a `key` from `FileAccess.signed_path/2` (public forms and chats, one or two days) |
| `shared/2` | GET | `/d/:token` | None: somebody shared it, until a date (`Files.share/2`) |

---

### `BlackboexWeb.TableController`

**File:** `controllers/table_controller.ex`

| Action | Method | Path | Auth |
|--------|--------|------|------|
| `export/2` | GET | `/orgs/:org_slug/projects/:project_slug/tables/:id/export` | Member of the project |

Sends the rows that the screen shows (`TableView` reads the same address) as a CSV file in chunks, so a large table never is whole in memory. An order by a column that is not there is a 404.

---

### `BlackboexWeb.ActivityController`

**File:** `controllers/activity_controller.ex`

| Action | Method | Path | Auth |
|--------|--------|------|------|
| `export/2` | GET | `/orgs/:org_slug/activity/export` | Owner or admin of the organization |

The CSV file of the activity, with the filters of the screen (`ActivityFilters`). `CsvDownload` sends it, as it does for tables.

---

### `BlackboexWeb.UserSessionController`

**File:** `controllers/user_session_controller.ex`

| Action | Method | Path | Auth |
|--------|--------|------|------|
| `create/2` | POST | `/users/log-in` | None (public) |
| `create/2` (magic link) | POST | `/users/log-in` (with `user[token]`) | None (public) |
| `check_code/2` | POST | `/users/log-in/code` | A session that waits for the code |
| `update_password/2` | POST | `/users/update-password` | `require_authenticated_user` |
| `delete/2` | DELETE | `/users/log-out` | None (session cleared regardless) |

**`create/2` — two login paths:**

1. **Magic link** — receives `user[token]` from the confirmation email. Calls `Accounts.login_user_by_magic_link/1`. On success, disconnects all other sessions for that token set, then calls `UserAuth.log_in_user/3`. On failure, flashes an error and redirects to `/users/log-in`.

2. **Email + password** — receives `user[email]` + `user[password]`. Calls `Accounts.get_user_by_email_and_password/2`. Error message deliberately does not distinguish "wrong password" from "unknown email" (prevents user enumeration). The email is echoed back (truncated to 160 chars) via flash.

Both paths end in `UserAuth.log_in_user/3`. When the person has the login in two steps, it only writes in the session who is waiting, and goes to `/users/log-in/code`.

**`check_code/2`:** Takes the code of the app or a recovery code (`TwoSteps.check/2`) and calls `UserAuth.finish_log_in/3`. Too many wrong codes, or a wait that expired, go back to `/users/log-in`.

**`update_password/2`:** Requires sudo mode (`Accounts.sudo_mode?/1` must be true). After update, existing tokens are invalidated and broadcast via `disconnect_sessions/1`, then a new session is created.

**`delete/2`:** Delegates entirely to `UserAuth.log_out_user/1`.

See `accounts/AGENTS.md § Auth Flow` for the complete step-by-step login sequence.

---

### `BlackboexWeb.SetupController`

**File:** `controllers/setup_controller.ex`

| Action | Method | Path | Auth |
|--------|--------|------|------|
| `finish/2` | GET | `/setup/finish?token=...` | One-time token |

Consumes a token issued by `BlackboexWeb.SetupTokens` (setup wizard or invitation) and logs the user in. A missing, used or expired token redirects to `/users/log-in`.

---

### `BlackboexWeb.FlowWebhookController`

**File:** `controllers/flow_webhook_controller.ex`

| Action | Method | Path | Auth |
|--------|--------|------|------|
| `execute/2` | POST | `/webhooks/flows/:org_id/:project_id/:flow_slug` | The secret of the flow, sent as `authorization: Bearer` or used to sign the body |
| `show_execution/2` | GET | `/webhooks/flows/:org_id/:project_id/:flow_slug/executions/:execution_id` | None |
| `resume/2` | POST | `/webhooks/flows/:org_id/:project_id/:flow_slug/executions/:execution_id/resume/:event_type` | None |
| `only_post/2` | GET | The addresses of `execute/2` and `resume/2` | None. Answers 405 |

Flow webhook URLs are deterministic and resolved by organization id, project id,
and flow slug. 401 without the secret or a signature, 429 with `retry-after` above the limit of the flow.
The addresses of an execution need no secret: its id cannot be guessed, and the flow gives it to who continues it.
Resume callbacks must include `execution_id` so the exact halted run is resumed. The payload is
the input of the next node. `execute/2` and `resume/2` answer the same way: 200 with the output,
200 `halted` with a `status_url` (and a `resume_url` when it waits for a webhook, not for a person), 202 when another process is running it, 422 when it failed.
An input that the Start step refuses answers 422 at once, also in a flow that answers before it runs. A list arrives
in `items`, and the texts of a form get the types of the Start fields. 413 for a form that is too large, and 415 for JSON
sent as a form. `show_execution/2` has the `resume_url` too. Every address in an answer is absolute.

---

### `BlackboexWeb.PublicApiController`

**File:** `controllers/public_api_controller.ex`

| Action | Method | Path | Auth |
|--------|--------|------|------|
| `show/2` | GET | `/p/:org_slug/:project_slug/:api_slug` | None (public) |

Serves public documentation for a published API:
1. `Apis.get_public_api_by_path/3` finds the API: published, with `visibility: "public"`.
2. On a miss → render `ErrorHTML` with status 404 (prevents leaking existence of unpublished/private APIs).

The "Public page" setting of the publish tab changes `visibility` and shows the link.

Renders `public_api_html/show.html.heex` with `api`, `org`, and `api_url`.

---

### `BlackboexWeb.ErrorHTML`

**File:** `controllers/error_html.ex`

The page for an address that is not there and for an error, inside the root layout (`render_errors` in `config/config.exs`).
It has words for 404, for 500 and more, and for the rest. `render(conn, :"404", what: :file)` changes them for a file.
It never says if something exists and is private.

---

### `BlackboexWeb.ErrorJSON`

**File:** `controllers/error_json.ex`

Invoked by Phoenix for JSON error responses (`:api` pipeline). Returns:

```json
{"errors": {"detail": "<status message>"}}
```

To add a custom 422: add `def render("422.json", _assigns)` before the catch-all clause.

---

## Auth and Organization Hooks

Auth flow (UserAuth module, session management, token types): see `accounts/AGENTS.md § Auth Flow`.

Organization and project hooks (load both into the scope at LiveView mount): see `hooks/AGENTS.md`.

---

## How to Add a New Controller

1. Create the module in `controllers/`:
   ```elixir
   defmodule BlackboexWeb.MyController do
     use BlackboexWeb, :controller

     @spec index(Plug.Conn.t(), map()) :: Plug.Conn.t()
     def index(conn, _params) do
       render(conn, :index, page_title: "My Page")
     end
   end
   ```
   Every public function requires `@spec` (enforced by Dialyzer and Credo).

2. Create the HTML module if rendering templates:
   ```elixir
   defmodule BlackboexWeb.MyHTML do
     use BlackboexWeb, :html
     embed_templates "my_html/*"
   end
   ```

3. Add the route in `router.ex` inside the appropriate scope and pipeline.

4. Choose the right pipeline:
   - Public: `:browser` only.
   - Authenticated HTML: `:browser` + `:require_authenticated_user` + `:audit_context`.
   - Webhook/external POST: `:api` only (no CSRF, no session).

5. Never call domain modules from templates — all data flows through context functions called from the controller action.

6. Never use `Repo.get!/2` with external data — use `Repo.get/2` + explicit pattern match on nil.

---

## Gotchas

- **User enumeration:** `UserSessionController.create/2` (password branch) does not distinguish "user not found" from "wrong password". Both return the same flash. Do not change this.

- **Session safety:** `current_scope` is always set after `fetch_current_scope_for_user` — either `%Scope{user: %User{}}` or `Scope.for_user(nil)`. Never pattern-match on `%Scope{}` without checking `.user`.

- **Sudo mode:** `update_password` asserts `true = Accounts.sudo_mode?(user)` — this raises `MatchError` if the window has passed (deliberate guard, not silent failure).

- **PublicApiController 404:** Both "org not found" and "api not found/unpublished/private" render the same 404. This is intentional — do not leak existence of non-public resources.

- **Remember-me inheritance:** Token rotation (reissuance) preserves the remember-me preference via `:user_remember_me` session flag without requiring the user to re-submit the form.
