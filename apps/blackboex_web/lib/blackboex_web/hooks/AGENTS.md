# LiveView on_mount Hooks

## Overview

`on_mount` hooks are called once per LiveView mount (and once per live navigation between views within the same `live_session`). They run before `mount/3` on the LiveView itself, in the order declared in the `live_session` block. Each hook receives `(action, params, session, socket)` and must return either `{:cont, socket}` to continue mounting or `{:halt, socket}` to abort (e.g. redirect).

Except `ConfirmDialog`, `ThingList` and `PlanReview`, the hooks in this directory are registered exclusively via `live_session ... on_mount: [...]` in `router.ex`. Never call them directly from a LiveView's `mount/3`.

---

## Hook Catalog

### `SetOrganizationFromUrl` (`hooks/set_organization_from_url.ex`)

**Purpose:** Reads `:org_slug` from URL params and resolves the matching organization + membership, writing both into `current_scope`. Redirects to `/users/log-in` when the slug is invalid or the user has no membership in that org.

**Sets assigns:**
- `socket.assigns.current_scope` — enriched with `organization` and `membership` via `Scope.with_organization/3`

**Use when:** All routes under `/orgs/:org_slug/`. Must be listed before any hook that depends on `current_scope.organization` (e.g. `SetProjectFromUrl`, `SetPreferredProject`).

**Side effects:** Redirects to `/users/log-in` (`:halt`) if the org slug is not found or user is not a member, and to `/users/settings/two-steps` when the organization needs the login in two steps and the person does not have it.

---

### `SetProjectFromUrl` (`hooks/set_project_from_url.ex`)

**Purpose:** Reads `:project_slug` from URL params and puts the project in the scope with `Projects.enter/2`, the only rule of who can enter a project.

**Requires:** `SetOrganizationFromUrl` (or equivalent) must have run first so `current_scope` already carries `organization` and `membership`.

**Sets assigns:**
- `socket.assigns.current_scope` — enriched with `project` and `project_membership` via `Scope.with_project/3`; `project_membership` is `nil` for org owners/admins

**Use when:** All routes under `/orgs/:org_slug/projects/:project_slug/`.

**Do NOT use when:** Org-scoped routes that have no `:project_slug` param — use `SetPreferredProject` there to populate a best-guess project for sidebar context.

**Side effects:** Redirects to `/users/log-in` (`:halt`) if the project slug is not found or the user has no access.

---

### `SpendingWarnings` (`hooks/spending_warnings.ex`)

Assigns `spending_warnings`: the limits of AI spending of the project that are close or reached. The
`app` and `editor` layouts show them above the page. `FlowLive.Edit` assigns it again, also with the
limit of the flow. It asks nothing to the database when the project has no limit.

### `PendingApprovals` (`hooks/pending_approvals.ex`)

**Purpose:** Subscribes to the approvals of the project and refreshes the sidebar, so its number is right while a page is open. `ApprovalLive.Index` also gets the message (`:approvals_changed`).

**Use when:** `:project_scoped` and `:project_editor`. It needs the project and the current path, so it comes after both hooks.

---

### `PlanReview` (`hooks/plan_review.ex`)

**Purpose:** Handles `toggle_plan_first`, `approve_plan` and `discard_plan` in the API, flow, page and playground editors. The hooks of the router run first, so `AuthorizeEvents` checks the policy before it.

**Use when:** A LiveView renders `<.plan_review_card>`. Register it in the LiveView itself: `on_mount BlackboexWeb.Hooks.PlanReview`. Assigns: `:pending_plan`, `:plan_first`, `:chat_loading`.

---

### `FlowLive.Debug` (`live/flow_live/debug.ex`)

**Purpose:** The part of the flow editor that finds and repairs problems: running an execution again, testing one step, the versions and the review of a proposal. Events that are not its own go on to `FlowLive.Edit`.

**Sets assigns:** `rerun`, `step_test`, `versions`, `selected_version`, `review`, `debug_task`, `debug_expanded`, `open_step`.

**Use when:** Only in `FlowLive.Edit`: `on_mount BlackboexWeb.FlowLive.Debug`. The hooks of the router run first, so `AuthorizeEvents` checks its events.

---

### `ConfirmDialog` (`hooks/confirm_dialog.ex`)

**Purpose:** Asks before an action runs. Handles `request_confirm` and `dismiss_confirm`, and closes the dialog when the confirmed event arrives.

**Sets assigns:** `confirm` — the open dialog, or `nil`.

**Use when:** A LiveView renders `<.confirm_dialog>`. Register it in the LiveView itself: `on_mount {BlackboexWeb.Hooks.ConfirmDialog, Module}`, where `Module` implements `build_confirm/2`.

**Notes:** The confirm button sends the real event (e.g. `"delete"`), so `AuthorizeEvents` checks it like any other event.

---

### `ThingList` (`hooks/thing_list.ex`)

**Purpose:** All that a list of things does: the search, the filter, the order and the page, which are in the address, and to rename, move and delete a thing. It reads the list again each 10 s.

**Sets assigns:** `list` — what `<.thing_list>` and `<.thing_card>` show. `list.details` is what `details/2` of the LiveView gave.

**Use when:** A LiveView lists things of one kind: `on_mount {BlackboexWeb.Hooks.ThingList, :tables}`, and its callbacks `list/2`, `details/2` and, if it has filters, `filters/0`. `by_hand?/0` is for a list whose order people choose.

**Notes:** It checks the policy of the kind itself (`BlackboexWeb.Things.can?/3`), with the roles that the person has now.

---

### `AuthorizeEvents` (`hooks/authorize_events.ex`)

**Purpose:** Checks `Blackboex.Policy` before an event that changes data. Its `@actions` map links each LiveView event to a policy action. A denied event shows "Not authorized." and never reaches the LiveView. The roles in the organization and in the project are read again on each check (`Projects.refresh/1`).

**Requires:** The organization and project hooks must run first.

**Rule:** A new `handle_event` that changes data needs an entry in `@actions`, or its own `Policy.authorize_and_track/3` call. Hiding the button is not enough. LiveComponent events (the sidebar tree) do not pass through this hook.

**Use when:** All sessions that have an organization.

---

### `SetPreferredProject` (`hooks/set_preferred_project.ex`)

**Purpose:** On routes without `:project_slug`, puts in the scope the last project that the user visited (`LastVisited`), so the sidebar still has a project. In the user settings, which have no `:org_slug`, it also puts the organization.

**Requires:** `SetOrganizationFromUrl` (or equivalent) must have run first.

**Sets assigns:**
- `socket.assigns.current_scope` — enriched with `project` and `project_membership` when a preferred project is found; unchanged when none is found

**Use when:** `live_session :org_scoped` — org dashboard and org-level management pages that do not encode a project in the URL.

**Do NOT use when:** Project-scoped routes (`:project_scoped`, `:project_editor`) — the project comes from the URL there via `SetProjectFromUrl`.

**Side effects:** None. Always returns `{:cont, socket}`.

---

### `TrackCurrentPath` (`hooks/track_current_path.ex`)

**Purpose:** Attaches a `handle_params` lifecycle hook that updates `current_path` on every navigation event. The sidebar uses `current_path` to highlight the active nav item.

**Sets assigns:**
- `socket.assigns.current_path` — initialized to `nil` on mount, then set to `URI.parse(url).path` on every `handle_params` call (including live navigations within the same session)

**Use when:** Any `live_session` whose layout contains a sidebar or navigation component that needs to know the active route. Present in all authenticated sessions: `:org_scoped`, `:project_scoped`, `:project_editor`, `:require_authenticated_user`.

**Do NOT use when:** `:current_user` (auth pages) and `:admin` sessions — those layouts do not use a path-sensitive sidebar.

**Side effects:** None. Always returns `{:cont, socket}`.

---

### `TrackLastVisited` (`hooks/track_last_visited.ex`)

**Purpose:** Persists the current org + project IDs as the user's last-visited workspace by calling `Accounts.touch_last_visited/3`. Runs after all scope hooks so it sees the fully resolved IDs. Writes are skipped when the scope has no org (e.g. unauthenticated or no-org state) and are internally guarded to avoid spurious DB writes when the value hasn't changed.

**Sets assigns:** None.

**Use when:** All sessions where users navigate org/project pages and you want "last visited" to be kept current: `:org_scoped`, `:project_scoped`, `:project_editor`.

**Side effects:** Calls `Accounts.touch_last_visited/3` (DB write). Always returns `{:cont, socket}`.

---

## Composition Patterns

Hooks run in the order listed in `on_mount: [...]`. The conventions below are derived directly from `router.ex`.

### Org-scoped routes (`/orgs/:org_slug/...`) — `:org_scoped`

```elixir
live_session :org_scoped,
  layout: {BlackboexWeb.Layouts, :app},
  on_mount: [
    {BlackboexWeb.UserAuth, :require_authenticated},           # 1. auth gate
    {BlackboexWeb.Hooks.SetOrganizationFromUrl, :default},     # 2. org from :org_slug param
    {BlackboexWeb.Hooks.SetPreferredProject, :default},        # 3. last-visited project, or the first one
    {BlackboexWeb.Hooks.AuthorizeEvents, :default},            # 4. policy of each event
    {BlackboexWeb.Hooks.TrackCurrentPath, :default},           # 5. sidebar active state
    {BlackboexWeb.Hooks.TrackLastVisited, :default}            # 6. persist last-visited workspace
  ]
```

Routes: org dashboard (`/orgs/:org_slug`), settings, members, project list.

---

### Project-scoped routes (`/orgs/:org_slug/projects/:project_slug/...`) — `:project_scoped`

```elixir
live_session :project_scoped,
  layout: {BlackboexWeb.Layouts, :app},
  on_mount: [
    {BlackboexWeb.UserAuth, :require_authenticated},           # 1. auth gate
    {BlackboexWeb.Hooks.SetOrganizationFromUrl, :default},     # 2. org from :org_slug param
    {BlackboexWeb.Hooks.SetProjectFromUrl, :default},          # 3. project from :project_slug param
    {BlackboexWeb.Hooks.AuthorizeEvents, :default},            # 4. policy of each event
    {BlackboexWeb.Hooks.TrackCurrentPath, :default},           # 5. sidebar active state
    {BlackboexWeb.Hooks.PendingApprovals, :default},           # 6. count in the sidebar
    {BlackboexWeb.Hooks.SpendingWarnings, :default},           # limits of AI spending
    {BlackboexWeb.Hooks.TrackLastVisited, :default}            # 7. persist last-visited workspace
  ]
```

Routes: project dashboard, APIs, flows, pages, playgrounds, API keys, members, settings.

---

### Project editor routes (`/orgs/:org_slug/projects/:project_slug/.../edit`) — `:project_editor`

```elixir
live_session :project_editor,
  layout: {BlackboexWeb.Layouts, :editor},
  on_mount: [
    {BlackboexWeb.UserAuth, :require_authenticated},           # 1. auth gate
    {BlackboexWeb.Hooks.SetOrganizationFromUrl, :default},     # 2. org from :org_slug param
    {BlackboexWeb.Hooks.SetProjectFromUrl, :default},          # 3. project from :project_slug param
    {BlackboexWeb.Hooks.AuthorizeEvents, :default},            # 4. policy of each event
    {BlackboexWeb.Hooks.TrackCurrentPath, :default},           # 5. sidebar active state
    {BlackboexWeb.Hooks.PendingApprovals, :default},           # 6. count in the sidebar
    {BlackboexWeb.Hooks.SpendingWarnings, :default},           # limits of AI spending
    {BlackboexWeb.Hooks.TrackLastVisited, :default}            # 7. persist last-visited workspace
  ]
```

Routes: API editor tabs, page editor, playground editor, flow editor.

Note: identical hook chain to `:project_scoped`; differs only in layout (`editor` vs `app`).

---

### Public auth routes (`/users/log-in`, `/invitations/:token`) — `:current_user`

```elixir
live_session :current_user,
  layout: {BlackboexWeb.Layouts, :auth},
  on_mount: [{BlackboexWeb.UserAuth, :mount_current_scope}]
```

Only mounts the scope (user may be nil); no org, no path tracking.

---

## Dependency Order Rules

When composing hooks for a new `live_session`, respect this ordering:

1. `{BlackboexWeb.UserAuth, :require_authenticated}` — always first; gates everything else
2. Scope resolution (org then project):
   - URL-based: `SetOrganizationFromUrl` → `SetProjectFromUrl`
   - Org-only with project hint: `SetOrganizationFromUrl` → `SetPreferredProject`
3. `TrackCurrentPath` — after scope is set (reads nothing from scope, but logically belongs after context is established)
4. `TrackLastVisited` — always last; depends on fully resolved scope to write correct IDs
