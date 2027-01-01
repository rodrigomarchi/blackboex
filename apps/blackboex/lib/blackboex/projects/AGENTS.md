# Projects — Groups resources within an organization

## Overview

`Blackboex.Projects` organizes APIs, Flows, Pages, and other resources into named workspaces within an Organization. Users can belong to specific projects with granular roles (`admin`, `editor`, `viewer`). Org owners and admins have implicit access to all projects; other users only see projects they are explicitly added to.

## Modules

### `Blackboex.Projects` (`lib/blackboex/projects.ex`)
Public facade. All callers (LiveViews, workers, policies) go through this module.

### `Blackboex.Projects.Project` (`lib/blackboex/projects/project.ex`)
Ecto schema for a project.

| Field | Type | Description |
|-------|------|-------------|
| `id` | `binary_id` | UUID primary key |
| `name` | `string` | Human-readable project name |
| `slug` | `string` | URL-safe identifier, auto-generated from name + 6-char Nanoid suffix. Immutable after creation |
| `description` | `string` | Optional description |
| `sample_workspace` | `boolean` | True for the managed initial examples project |
| `sample_manifest_version` | `string` | Last synced sample manifest version |
| `sample_synced_at` | `utc_datetime_usec` | Last sample sync timestamp |
| `history_days` | `integer` | For how many days `Blackboex.History` keeps what ended: 30, 90 (default), 180 or 365. `nil` keeps everything |
| `ai_limit_micros` | `LLM.Cost` | How much its AI can cost in a month, in millionths of a dollar. `nil` is no limit |
| `organization_id` | `binary_id` FK | Owning organization |

Unique constraint: `(organization_id, slug)` — slugs are unique per org.

**Slug generation:** `name` is lowercased, non-alphanumeric chars stripped, spaces replaced with hyphens, then a 6-char random suffix is appended (e.g. `"My API"` → `"my-api-x3k9mz"`). Slug is immutable — `update_changeset/2` does not accept slug changes.

### `Blackboex.Projects.ProjectMembership` (`lib/blackboex/projects/project_membership.ex`)
Join table between projects and users with a role.

| Field | Type | Description |
|-------|------|-------------|
| `id` | `binary_id` | UUID primary key |
| `role` | `Ecto.Enum` | `:admin`, `:editor`, or `:viewer` |
| `project_id` | `binary_id` FK | Project |
| `user_id` | `integer` FK | User (integer FK matching `accounts` users table) |

Unique constraint: `(project_id, user_id)` — a user has at most one role per project.

### `Blackboex.Projects.ProjectQueries` (`lib/blackboex/projects/project_queries.ex`)
Query builders only — no `Repo` calls, no side effects.

| Function | Description |
|----------|-------------|
| `by_org_and_slug/2` | Single project by org + slug |
| `by_org_and_id/2` | Single project by org + id |
| `for_user/2` | Projects accessible to a user: all projects if user is org owner/admin, otherwise only projects with a `ProjectMembership` |
| `with_counts/1` | Composable: adds to `for_user/2` the counts of pages, APIs, flows, playgrounds and approvals that wait, in one SQL query |

## Public API

### Project CRUD

| Function | Signature | Returns | Description |
|----------|-----------|---------|-------------|
| `create_project/3` | `(org, user, attrs)` | `{:ok, %{project: Project.t(), membership: ProjectMembership.t()}}` | Creates project + adds creator as `:admin` in a transaction |
| `enter/2` | `(scope, project \| project_id)` | `{:ok, Scope.t()} \| {:error, :forbidden}` | **The rule of who enters a project.** The scope that returns has the project and the role of the user in it |
| `can_enter?/2` | `(user, project)` | `boolean()` | The same rule, without a scope. False also when the organization needs the login in two steps and the person does not have it |
| `list_user_projects/2` | `(organization_id, user_id)` | `[Project.t()]` | The projects that the user can enter |
| `contents/1` | `([Project.t()])` | `%{id => %{area => count}}` | What each project has, the approvals that wait and the runs that failed in the last day. The areas are the keys of `BlackboexWeb.Areas` |
| `enter_all/2` | `(scope, [Project.t()])` | `%{id => scope}` | The scope of the person in each project, for a list |
| `list_user_projects_with_counts/2` | `(organization_id, user_id)` | `[%{project: Project.t(), pages_count: integer(), ...}]` | The same, with the counts of what each one has |
| `get_project/2` | `(organization_id, project_id)` | `Project.t() \| nil` | Org-scoped fetch by ID |
| `ensure_in_org/2` | `(project_id, organization_id)` | `:ok \| {:error, :forbidden}` | Checks that a project belongs to an org. `nil` ids pass: the changeset requires them |
| `get_project_by_slug/2` | `(organization_id, slug)` | `Project.t() \| nil` | Org-scoped fetch by slug |
| `get_default_project/1` | `(organization_id)` | `Project.t() \| nil` | Oldest project for an org (used as fallback) |
| `update_project/2` | `(project, attrs)` | `{:ok, Project.t()}` | Updates `name`, `description`, `history_days` and `ai_limit_micros` only; slug is immutable |
| `delete_project/1` | `(project)` | `{:ok, Project.t()}` | Hard deletes the project |

### Membership Management

| Function | Signature | Returns | Description |
|----------|-----------|---------|-------------|
| `add_project_member/3` | `(project, user, role)` | `{:ok, ProjectMembership.t()}` | Adds a user to a project with a role |
| `remove_project_member/1` | `(membership)` | `{:ok, ProjectMembership.t()}` | Removes a member from a project |
| `update_project_member_role/2` | `(membership, role)` | `{:ok, ProjectMembership.t()}` | Changes a member's role |
| `get_project_membership/2` | `(project, user)` | `ProjectMembership.t() \| nil` | Looks up a specific membership |
| `list_project_members/1` | `(project_id)` | `[ProjectMembership.t()]` | All members with user preloaded |
| `list_eligible_members/2` | `(org, project)` | `[Membership.t()]` | Org members not yet in the project (for add-member UI) |

## Access Rules

- Org `owner` and `admin` roles have implicit access to **all** projects in their org
- All other org members can only see and access projects where they have an explicit `ProjectMembership`
- `ProjectQueries.for_user/2` encodes this logic at the query level — always use it for user-facing project lists
- `enter/2` is the check of one project. Never compare roles in another place, and never use the scope of the open project for an item of another project: the role can be different there

## Invariants

- `create_project/3` always runs in `Repo.transact/1` and returns `{:error, changeset}` on failure — project creation and creator membership are atomic
- Slug is **immutable** after creation — `update_changeset/2` only accepts `name` and `description`
- `get_project/2` and `get_project_by_slug/2` are org-scoped — never use `Repo.get/2` directly from web/worker code
- Every new project gets the creating user as `:admin` — there is always at least one admin member
- Every new organization starts with exactly one managed sample project named `"Examples"`.
- `Blackboex.Samples.Manifest` is the only source of truth for examples/templates; never duplicate sample catalogues in seeds or UI.
- Sample sync updates records with `sample_uuid`, except the examples that a person changed. It never touches records without it.
