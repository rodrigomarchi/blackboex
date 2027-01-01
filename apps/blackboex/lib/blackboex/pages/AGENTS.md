# Pages Context

Free-form Markdown pages within projects for planning, documentation, and notes.

## Modules

| Module | Role |
|--------|------|
| `Blackboex.Pages` | Facade — CRUD operations, `change_page/2` |
| `Blackboex.Pages.Page` | Schema — title, slug, content (text), status (draft/published), project_id, organization_id, user_id |
| `Blackboex.Pages.PageQueries` | Query builders — `list_for_project/1`, `by_project_and_slug/2`, `search/2` |

## Public API

| Function | Signature | Returns | Description |
|----------|-----------|---------|-------------|
| `starters/0` | `()` | `[map()]` | The pages to start from, of `Pages.Starters` |
| `max_depth/0` | `()` | `pos_integer()` | How many levels the pages can have. `create_page/1` and `move_page/3` refuse more |
| `list_for_project/1`, `tree/1`, `siblings/1` | `(project_id)`, `([Page.t()])`, `(page)` | `[Page.t()]`, `[map()]`, `[Page.t()]` | The pages in their order, the same as a tree, and the ones in the same place |
| `list_page_tree/1` | `(project_id)` | `[map()]` | Nested tree: `%{page: Page.t(), children: [...]}` |
| `create_page/1` | `(attrs)` | `{:ok, Page.t()} \| {:error, ...}` | Creates a page. Its project must be of the organization, and its parent of the project (composite FK `pages_parent_id_fkey`) |
| `get_page/2` | `(project_id, page_id)` | `Page.t() \| nil` | Fetch by project + id |
| `get_for_org/2` | `(org_id, page_id)` | `Page.t() \| nil` | Org-scoped fetch by id; returns nil when not found or cross-org |
| `get_page_by_slug/2` | `(project_id, slug)` | `Page.t() \| nil` | Fetch by project + slug |
| `update_page/2` | `(page, attrs)` | `{:ok, Page.t()} \| {:error, ...}` | Update title, content, status; slug is immutable. The collections of documents that have the page read it again |
| `delete_page/1` | `(page)` | `{:ok, Page.t()} \| {:error, ...}` | Delete a page (children become root) |
| `move_page/3` | `(page, new_parent_id, position)` | `{:ok, Page.t()} \| {:error, atom() \| Ecto.Changeset.t()}` | Moves a page in the tree, before the one that is there, and gives the others their new positions; validates depth ≤5, no circular refs |
| `change_page/2` | `(page, attrs \\ %{})` | `Ecto.Changeset.t()` | Build changeset for form use |
| `record_ai_edit/3` | `(page, new_content, scope)` | `{:ok, Page.t()} \| {:error, Ecto.Changeset.t() \| :unauthorized}` | Applies an AI-generated content update. Defense-in-depth IDOR check: `page.organization_id` must equal `scope.organization.id`. Only `:content` is mutated. Called from `Blackboex.Agents.Adapters.Page.apply_result/2`. |

## Key Patterns

- **Slug**: Auto-generated from title with nanoid hash, immutable after creation (`update_changeset` excludes slug)
- **Content validation**: Max 1MB (1,048,576 chars)
- **LIKE search**: Sanitizes `%`, `_`, `\` wildcards before interpolation
- **Denormalized `organization_id`**: Follows project-scoped entity convention (same as Api, Flow). Tenant coherence is DB-enforced by a composite FK `(project_id, organization_id) → projects(id, organization_id)` (`pages_project_id_fkey`, `match: :full`); `changeset/2` declares `foreign_key_constraint(:project_id)`. Locked by `Blackboex.Tenancy.CompositeTenantFkTest`.
- **Status CHECK (DB backstop)**: `pages_status_check` mirrors `@valid_statuses` (`draft`/`published`) alongside `validate_inclusion/3`; a raw out-of-range write raises `Ecto.ConstraintError` (`type: :check`). Locked by `Blackboex.Tenancy.EnumCheckConstraintsTest`.
- Managed sample pages store `sample_uuid` and `sample_manifest_version`; `Blackboex.Samples.Manifest` is the source of truth. They are the guide of the product: people read and copy them, and each version rewrites them.

## Policy Rules

Defined in `Blackboex.Policy` under `object :page`:
- `:create` / `:update` — owner, admin, member, project editor
- `:read` — owner, admin, member, project viewer
- `:delete` — owner, admin, project admin

## Fixtures

`Blackboex.PagesFixtures.page_fixture/1` — auto-imported via DataCase/ConnCase.
Named setup: `create_page/1` (requires `:user` + `:org` in context).
