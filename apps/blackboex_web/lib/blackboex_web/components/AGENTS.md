# AGENTS.md — Component Catalog for BlackboexWeb

## CRITICAL RULE — READ BEFORE WRITING ANY UI

**Every LiveView HEEx template MUST be a composition of components from this catalog.**

- NO raw `<div>`, `<span>`, `<h1>`, `<p>`, `<table>`, `<form>`, `<input>`, `<button>` tags in LiveView templates when a component exists for the purpose.
- NO inline `style="..."` attributes — use Tailwind utility classes via the `class` attribute only.
- NO duplicating component logic — always use the component.
- NO creating a new custom element when a component already handles the job.
- Check this catalog FIRST before writing any markup.

Violation of this rule creates inconsistent UI, breaks dark mode, bypasses semantic color tokens, and makes future refactors much harder.

### Writing a component in `ui/`

`use BlackboexWeb.Component` gives it `classes/1` (Tailwind class merging) and `BlackboexWeb.ComponentHelpers`:
`side_variant/2`, `variant_class/2`, `prepare_assign/1`, `style/1` and `<.dynamic tag={...}>`.
Every form with `phx-change` needs an `id`; tests raise without one.

---

## Quick-Reference Lookup

| Need | Component | Module |
|------|-----------|--------|
| Page title + actions | `<.header>` | `ui/header.ex` |
| Data display | `<.table>` | `ui/table.ex` |
| User input | `<.input>` (form_field) | `ui/form_field.ex` |
| Action trigger | `<.button>` | `ui/button.ex` |
| Status indicator | `<.badge>` | `ui/badge.ex` |
| Empty content | `<.empty_state>` | `shared/empty_state.ex` |
| Loading state | `<.spinner>` | `ui/spinner.ex` |
| Modal dialog | `<.modal>` | `ui/modal.ex` |
| Metrics display | `<.stat_card>` | `shared/stat_card.ex` |
| A chart of bars with axes, such as a number for each day | `<.bar_chart>` | `shared/charts.ex` |
| Where a total comes from, one row for each part | `<.breakdown>` | `shared/breakdown.ex` |
| Goes from one month to another | `<.month_nav>` | `shared/month_nav.ex` |
| Warning of a limit of AI spending, above every page of a project | `<.spending_banner>` | `shared/spending_banner.ex` |
| Key-value pairs | `<.description_list>` | `shared/description_list.ex` |
| Usage meter | `<.progress_bar>` | `shared/progress_bar.ex` |
| Dropdown actions | `<.dropdown_menu>`, `<.menu_item>` | `ui/dropdown_menu.ex` |
| Section that opens and closes | `<.disclosure>` | `ui/disclosure.ex` |
| Content sections | `<.card>` | `ui/card.ex` |
| Virtual file tree | `<.file_tree>` | `editor/file_tree.ex` |
| File editor display | `<.file_editor>` | `editor/file_editor.ex` |
| Section title | `<.section_heading>` | `ui/section_heading.ex` |
| Form-free label | `<.field_label>` | `ui/field_label.ex` |
| Form-free input | `<.inline_input>` | `ui/inline_input.ex` |
| Form-free select | `<.inline_select>` | `ui/inline_select.ex` |
| Form-free textarea | `<.inline_textarea>` | `ui/inline_textarea.ex` |
| Status dot | `<.status_dot>` | `ui/status_dot.ex` |
| Code editor (CodeMirror) | `<.code_editor_field>` | `shared/code_editor_field.ex` |
| API key flash banner | `<.plain_key_banner>` | `shared/plain_key_banner.ex` |
| Inline code snippet | `<.inline_code>` | `shared/inline_code.ex` |
| Who did what, one day after another | `<.activity_feed>` | `shared/activity_feed.ex` |
| Picture that a phone reads | `<.qr_code>` | `shared/qr_code.ex` |
| Compact metric box | `<.stat_mini>` | `shared/stat_mini.ex` |
| Icon marker (colored chip) | `<.icon_badge>` | `shared/icon_badge.ex` |
| Execution history sidebar | `<.execution_history>` | `editor/execution_history.ex` |
| Terminal-style output pane | `<.terminal_output>` | `editor/terminal_output.ex` |
| Dashboard tab nav | `<.dashboard_nav>` | `shared/dashboard_nav.ex` |
| Editor tab scroll wrapper | `<.editor_tab_panel>` | `shared/editor_tab_panel.ex` |
| Form/modal button row | `<.form_actions>` | `shared/form_actions.ex` |
| Horizontal list item row | `<.list_row>` | `shared/list_row.ex` |
| On/off switch for something that changes at once, without a save button | `<.switch>` | `ui/switch.ex` |
| Panel that opens beside the canvas of an editor, with a header and a body that scrolls | `<.drawer>` | `shared/drawer.ex` |
| Tiles with an icon, to choose one of a few options that deserve a picture | `<.choice_tiles>` | `shared/choice_tiles.ex` |
| Things to allow, each with a second option when it is on | `<.permission_list>` | `shared/permission_list.ex` |
| Data for people to read: a line for each field, in place of raw JSON | `<.data_view>` | `shared/data_view.ex` |
| Times in words: "in 2 h", "5 min ago", "Tomorrow, 09:00" (functions) | `TimeFormat` | `time_format.ex` |
| A grid of small values that turn on and off, such as hours or days | `<.toggle_grid>` | `shared/toggle_grid.ex` |
| Parts of a long form: the title at the left and the fields at the right | `<.form_section>`, `<.form_choice>` | `shared/form_section.ex` |
| A short line of help, warning or error next to what it is about | `<.hint>` | `shared/hint.ex` |
| Tabs that are pages | `<.link_tabs>` | `shared/link_tabs.ex` |
| The screen of a list of things | `<.thing_list>` | `shared/thing_list.ex` |
| A thing in its list | `<.thing_card>`, `<.preview_sheet>` | `shared/thing_card.ex` |
| The ways to start a new thing | `<.start_points>` | `shared/start_points.ex` |
| Small pictures of what is inside a flow, an API, a playground or a page | `<.flow_picture>`, `<.api_picture>`, `<.code_picture>`, `<.page_picture>`, `<.paper_picture>` | `shared/pictures.ex` |
| The colored place of a picture | `<.preview_area>` | `shared/thing_card.ex` |
| The header of the screen of a thing | `<.thing_header>` | `shared/thing_header.ex` |
| Something to do in a header | `<.header_action>` | `shared/page.ex` |
| If an API is published, or what AI does with it | `<.api_status>` | `apis/api_status.ex` |
| The menu of a thing | `<.thing_menu>` | `shared/thing_card.ex` |
| A small round link for a filter or a category | `<.pill_link>` | `shared/pill_link.ex` |
| The pages of a project, one inside the other | `<.page_tree>`, `<.found_pages>` | `pages/page_tree.ex` |
| Filters of a list, with how many each one has | `<.filter_tabs>` | `shared/filter_tabs.ex` |
| An address to share | `<.copy_link>` | `shared/copy_link.ex` |
| A small chart for a card | `<.mini_bars>` | `shared/mini_bars.ex` |
| Previous and next, under a long list | `<.pager>` | `shared/pager.ex` |
| Chooses the color of a page for people | `<.color_swatches>` | `shared/color_swatches.ex` |
| Where something of ours goes in the site of somebody else | `<.site_preview>` | `shared/site_preview.ex` |
| A field for a value whose type comes from data: a column, or a field of a form | `<.value_field>`, `<.value_input>` | `shared/value_field.ex` |
| A file inside a text, a row or a message | `<.file_chip>`, `<.file_chips>`, `<.file_picture>` | `shared/file_chip.ex` |
| Where a person drops or chooses files | `<.file_drop>`, `<.chosen_files>` | `shared/file_drop.ex` |
| How good the answers of a flow are, and what changed | `<.quality_score>`, `<.quality_status>`, `<.quality_change>`, `<.check_list>` | `flow_editor/quality.ex` |
| Write what a good answer has | `<.add_check>`, `<.check_fields>`, `<.check_icons>` | `flow_editor/quality.ex` |
| What a flow takes to another project or a file | `<.transfer_route>`, `<.transfer_plan>`, `<.package_contents>` | `flow_editor/transfer_plan.ex` |
| One file of the project: its card, and its panel with what uses it | `<.file_card>`, `<.file_drawer>` | `files/file_card.ex`, `files/file_drawer.ex` |
| How something ended: an icon, a title and what to do next | `<.outcome>` | `shared/outcome.ex` |
| The lines that changed in a text | `<.text_diff>` | `shared/text_diff.ex` |
| A card that is a link: a picture, a title and a line that says what comes next | `<.link_tile>` | `shared/link_tile.ex` |
| Chooses one item of a long list by its name | `<.item_picker>` | `shared/item_picker.ex` |
| Hours of the day and days of the week at a glance | `<.clock_dial>`, `<.week_strip>` | `shared/clock_dial.ex` |
| The next 24 hours, with a lane for each thing and a mark for each time something happens | `<.day_timeline>` | `shared/day_timeline.ex` |
| The last results of something that repeats, one bar for each | `<.status_strip>` | `shared/status_strip.ex` |
| A calendar of the next weeks with some days lit | `<.day_calendar>` | `shared/day_calendar.ex` |
| What comes next, in order | `<.upcoming_list>` | `shared/upcoming_list.ex` |
| Rows of a table of the project, with the look of each type | `<.data_grid>` | `tables/data_grid.ex` |
| Type of a column: icon, name, operators; a value as people read it | `<.type_icon>`, `<.column_chips>`, `<.cell>` | `tables/table_format.ex` |
| Conditions on columns, one in each line | `<.filter_rows>` | `tables/filter_rows.ex` |
| Columns of a table inside its form | `<.column_editor>` | `tables/column_editor.ex` |
| Panels beside the rows: a row, a CSV file, how to use the table | `<.row_drawer>`, `<.import_drawer>`, `<.use_drawer>` | `tables/table_drawers.ex` |
| A document of a collection: its row, picture and state, and what a search found | `<.document_row>`, `<.document_picture>`, `<.document_status>`, `<.hit_card>` | `knowledge/documents.ex` |
| Panels beside the documents: add, one document, how to use them | `<.add_drawer>`, `<.document_drawer>`, `<.use_drawer>` | `knowledge/knowledge_drawers.ex` |
| One way to use something, with its picture | `<.how_to>` | `shared/how_to.ex` |
| Page content wrapper | `<.page>` / `<.page_section>` | `shared/page.ex` |
| Flat internal panel | `<.panel>` | `shared/panel.ex` |
| Elixir playground editor | `<.playground_editor_field>` | `shared/playground_editor_field.ex` |
| Inline key-value chip | `<.stat_chip>` | `shared/stat_chip.ex` |
| Responsive stat card grid | `<.stat_grid>` | `shared/stat_grid.ex` |
| WYSIWYG rich text editor | `<.tiptap_editor_field>` | `shared/tiptap_editor_field.ex` |
| Underline-style tab bar | `<.underline_tabs>` | `shared/underline_tabs.ex` |
| Code language micro-label | `<.code_label>` | `editor/code_label.ex` |
| Auto-save state indicator | `<.save_indicator>` | `editor/save_indicator.ex` |
| Unified AI chat (Flow/Page/Playground) | `<.agent_chat variant={...}>` | `editor/agent_chat.ex` |
| Unified agent chat shell + timeline | `<.agent_chat_panel>` / `<.basic_timeline>` | `editor/chat/panel.ex` |
| Leaf plan review card + "Plan first" toggle | `<.plan_review_card>` / `<.plan_first_toggle>` | `editor/plan_review_card.ex` |
| Unified nav tree | `<SidebarTreeComponent>` (live_component) | `sidebar_tree_component.ex` |

### CSS Utilities (defined in `assets/css/app.css`)

| Utility | Purpose |
|---------|---------|
| `.text-muted-caption` | `text-xs text-muted-foreground` — compact muted text |
| `.text-muted-description` | `text-sm text-muted-foreground` — description text |
| `.link-muted` | Muted link with hover transition (breadcrumbs, refs) |
| `.link-entity` | Primary-colored entity link with hover underline |
| `.link-primary` | `text-xs text-primary hover:underline` — inline primary action link |
| `.link-destructive` | `text-xs text-destructive hover:underline` — inline destructive action link |
| `.section-label` | `flex items-center gap-1.5 text-sm font-medium text-muted-foreground` — icon+label section header (combine with `mb-3`/`mb-4`) |
| `.clickable-item` | `rounded border p-1.5 text-2xs cursor-pointer hover:bg-accent` — clickable list row (e.g. history items) |

---

## Auto-Import vs Explicit Import

**Auto-imported** via `use BlackboexWeb, :live_view` / `:html` / `:live_component`:
`Icon`, `Button`, `Flash`/`flash_group`, `FormField` (`<.input>`), `Table`, `Header`, `Helpers`, `StatusHelpers`, `Logo`, `JS`

**Explicit import required** (add to LiveView module):
`Badge`, `Card`, `Modal`, `DropdownMenu`, `Label`, `Input` (raw), `UI.Disclosure`, `Spinner`, `SectionHeading`, `FieldLabel`, `InlineInput`, `InlineSelect`, `InlineTextarea`, `StatusDot`, `UI.ActionRow`, `UI.Switch`, `Shared.Drawer`, `Shared.ChoiceTiles`, `Shared.ToggleGrid`, `Shared.FormSection`, `Shared.Hint`, `Shared.LinkTile`, `Shared.Outcome`, `Shared.TextDiff`, `Shared.ItemPicker`, `Shared.ClockDial`, `Shared.DayTimeline`, `Shared.StatusStrip`, `Shared.DayCalendar`, `Shared.UpcomingList`, `Shared.CategoryPills`, `Shared.Charts`, `Shared.CodeEditorField`, `Shared.DashboardHelpers`, `Shared.DashboardNav`, `Shared.DescriptionList`, `Shared.EditorTabPanel`, `Shared.EmptyState`, `Shared.FormActions`, `Shared.IconBadge`, `Shared.InlineCode`, `Shared.ListRow`, `Shared.ModeToggle`, `Shared.Page`, `Shared.Panel`, `Shared.PlainKeyBanner`, `Shared.PlaygroundEditorField`, `Shared.ProgressBar`, `Shared.StatCard`, `Shared.StatChip`, `Shared.StatGrid`, `Shared.StatMini`, `Shared.TemplateGrid`, `Shared.TiptapEditorField`, `Shared.UnderlineTabs`

All from `BlackboexWeb.Components.*`.

**Editor function components** (import `BlackboexWeb.Components.Editor.*`):
`CommandPalette` → `<.command_palette>`, `ValidationDashboard` → `<.validation_dashboard>`, `StatusBar` → `<.status_bar>`, `CodeViewer` → `<.code_viewer>`, `CodeLabel` → `<.code_label>`, `SaveIndicator` → `<.save_indicator>`, `AgentChat` → `<.agent_chat variant={:flow \| :page \| :playground}>`

**Agent chat UI rule**:
All user-facing AI chat surfaces (API, Page, Playground, Flow) MUST compose `BlackboexWeb.Components.Editor.Chat.Panel` (`<.agent_chat_panel>`, `<.basic_timeline>`, and common timeline steps). Agent-specific chat modules are adapters only: they may map domain events and preserve LiveView event contracts, but they must not duplicate shell, composer, empty state, message bubble, streaming, or thinking markup.
Durable cancel controls also belong in this shared shell: adapters pass `show_cancel?`/`cancel_event` only when a backend `current_run_id` exists. API chat uses `"cancel_pipeline"`; Page, Flow, and Playground chats use `"cancel_chat"`.

**Editor LiveComponents** (use `<.live_component module={...}>`):
`Editor.ChatPanel`, `Editor.RequestBuilder`, `Editor.ResponseViewer`

**Editor pure-Elixir helpers** (import, no HEEx):
`Editor.ChatPanelHelpers` — `tool_icon/1`, `format_tool_display_name/1`, `group_events/1`, `has_active_tool_call?/1`, `format_timestamp/1`, `format_tokens/1`, `format_cost/1`, `short_model/1`, `run_type_icon/1`, `run_type_label/1`, `format_diff_summary/1`, `test_summary/1`, `quick_actions/1`, `looks_like_code?/1`

**Shared pure-Elixir helpers** (import, no HEEx):
`Shared.DashboardHelpers` — `format_number/1`, `format_cost/1`, `format_tokens/1`, `format_duration/1`, `format_latency/1`

---

## Layout System

| Layout | Use When | Declaration |
|--------|----------|-------------|
| `app` | Standard authenticated pages | `use BlackboexWeb, :live_view` (default) — provides nav bar, `max-w-6xl` container |
| `auth` | Login/registration pages | `on_mount` auth hooks + `:auth` layout |
| `public` | Pages for people outside the platform | `/f/:token`: only the flash; the page brings its look with `<.public_frame>` |

Flash: always use `put_flash/3` in handlers. `<.flash_group flash={@flash} />` is embedded in all layouts — do not place `<.flash>` directly in page templates.

---

## Component Catalog

### Auto-imported (no explicit import needed)

---

#### `<.icon>`

Module: `BlackboexWeb.Components.Icon`

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `name` | `:string` | required | Hero icon name, e.g. `"hero-x-mark"` |
| `class` | `:any` | `"size-4"` | CSS classes for sizing and color |

Styles via suffix: default (outline), `-solid`, `-mini`, `-micro`. Common sizes: `size-3`–`size-8`. Color inherits `currentColor`; override with `text-*` utilities.

Common icons: `hero-bolt` (APIs), `hero-key` (keys), `hero-cog-6-tooth` (settings), `hero-plus` (add), `hero-trash` (delete), `hero-eye` (view), `hero-pencil-square` (edit), `hero-check-circle` (success), `hero-x-circle` (error), `hero-exclamation-circle` (warning), `hero-arrow-path` (refresh — add `animate-spin`), `hero-ellipsis-horizontal` (more menu), `hero-x-mark` (close), `hero-sparkles` (AI), `hero-beaker` (tests), `hero-document-text` (docs), `hero-command-line` (palette).

---

#### `<.button>`

Module: `BlackboexWeb.Components.Button`

Renders `<button>` by default. When `navigate`, `patch`, or `href` is provided, renders `<.link>` instead.

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `type` | `:string` | `nil` | HTML button type (`"button"`, `"submit"`, `"reset"`) |
| `variant` | `:string` | `"default"` | `default`, `primary`, `secondary`, `destructive`, `outline`, `ghost`, `ghost-muted`, `ghost-dark`, `success`, `info`, `link` |
| `size` | `:string` | `"default"` | `default`, `sm`, `lg`, `icon`, `icon-sm`, `icon-xs`, `compact`, `pill`, `micro`, `list-item` |
| `class` | `:any` | `nil` | Additional CSS classes |
| `navigate` / `patch` / `href` | global | — | Renders as `<.link>` |
| `disabled` / `phx-click` | global | — | Standard button attrs |

Slot: `:inner_block` (required)

```heex
<.button variant="primary" phx-click="save">Save</.button>
<.button variant="ghost" size="icon"><.icon name="hero-ellipsis-horizontal" /></.button>
<.button variant="link" navigate={~p"/apis"}>Back</.button>
```

---

#### `<.input>` (form-aware, FormField)

Module: `BlackboexWeb.Components.FormField`

Form-integrated input with label, errors, and Phoenix.HTML.FormField support. Always use this (not the raw `Input`) when working with Phoenix forms. Field errors are shown when the input has been used or when the form source has a non-nil action, so submit-time and database constraint errors are visible.

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `field` | `Phoenix.HTML.FormField` | — | Form field, e.g. `@form[:email]` |
| `label` | `:string` | `nil` | Label text shown above the input |
| `type` | `:string` | `"text"` | `checkbox`, `date`, `datetime-local`, `email`, `file`, `number`, `password`, `search`, `select`, `tel`, `text`, `textarea`, `time`, `url`, `hidden` |
| `errors` | `:list` | `[]` | Error messages (auto-extracted from field) |
| `prompt` | `:string` | `nil` | Placeholder option for select |
| `options` | `:list` | — | Options for select type |
| `multiple` | `:boolean` | `false` | Multiple select |
| `class` / `error_class` | `:any` | `nil` | Override input/error-state classes |
| `rest` | global | — | `autocomplete`, `disabled`, `placeholder`, `readonly`, `required`, `rows`, etc. |

```heex
<.input field={@form[:email]} type="email" label="Email" />
<.input field={@form[:role]} type="select" label="Role"
  options={[{"Admin", "admin"}, {"User", "user"}]} prompt="Select role" />
<.input field={@form[:bio]} type="textarea" label="Bio" rows="4" />
```

---

#### `<.table>`

Module: `BlackboexWeb.Components.Table`

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `id` | `:string` | required | DOM id for the tbody |
| `rows` | `:list` | required | List or LiveStream |
| `row_id` | `:any` | `nil` | Function generating row DOM id |
| `row_click` | `:any` | `nil` | Function for `phx-click` per row |
| `row_item` | `:any` | `Function.identity/1` | Mapping function for each row |

Slots:
- `:col` — required, with `label` attr; uses `:let={item}` to access row data
- `:action` — optional last column for action buttons; uses `:let={item}`

```heex
<.table id="users" rows={@users} row_click={&JS.navigate(~p"/users/#{&1.id}")}>
  <:col :let={u} label="Name">{u.name}</:col>
  <:col :let={u} label="Status"><.badge class={api_key_status_classes(u.status)}>{u.status}</.badge></:col>
  <:action :let={u}><.button variant="ghost" size="icon" phx-click="delete" phx-value-id={u.id}><.icon name="hero-trash" class="text-destructive" /></.button></:action>
</.table>
```

---

#### `<.header>`

Module: `BlackboexWeb.Components.Header`

Page-level heading with optional subtitle and action area.

Slots:
- `:inner_block` — required; the main title text
- `:subtitle` — optional descriptive text below the title
- `:actions` — optional; slot for primary action button(s) rendered on the right. Header is always a flex row regardless of whether actions are present.

```heex
<.header>
  API Keys
  <:subtitle>Manage your API keys.</:subtitle>
  <:actions>
    <.button variant="primary" navigate={~p"/api-keys/new"}>New Key</.button>
  </:actions>
</.header>
```

---

#### Logo components

Module: `BlackboexWeb.Logo`

| Component | Attrs | Description |
|-----------|-------|-------------|
| `<.logo_icon>` | `class` (default `"size-6"`) | Hexagon + pipe symbol SVG |
| `<.logo_full>` | `class` (default `"h-7"`) | Icon + "BlackBoex" wordmark, wrapped in `<a href="/">` |

---

#### Status helper functions (StatusHelpers)

Elixir functions, not components. Use to build `class` attribute values on `<.badge>`.

| Function | Input | Output |
|----------|-------|--------|
| `api_status_classes/1` | `"draft"`, `"compiled"`, `"published"`, `"archived"` | Full badge classes (border + bg + text) |
| `api_status_border/1` | same | Border + text only (for inline chips) |
| `process_status_classes/1` | `"pending"`, `"generating"`, `"validating"`, `"running"` | Badge classes for agent process states |

| `api_key_status_classes/1` | `"Active"`, `"Expired"`, `"Revoked"` | API key status badge classes |
| `execution_status_classes/1` | `"completed"`, `"running"`, `"failed"`, `"pending"`, `"cancelled"`, `"halted"` | Flow execution badge classes |
| `execution_status_dot/1` | same | Solid background for status dot circles |
| `field_type_classes/1` | `"string"`, `"integer"`, `"float"`, `"boolean"`, `"array"`, `"object"` | Schema type color classes |
| `chart_color/1` | `:primary`, `:error`, `:warning`, `:success`, `:accent`, `:axis` | CSS variable string for SVG fills |

```heex
<.badge class={api_status_classes(@api.status)}>{@api.status}</.badge>
<.badge class={execution_status_classes("completed")}>completed</.badge>
```

#### CSS Design Tokens

All colors use semantic tokens defined in `app.css`. **Never use raw Tailwind color names** (e.g., `text-green-500`).

| Token Group | Example Classes | Use For |
|-------------|----------------|---------|
| Semantic feedback | `text-success-foreground`, `bg-warning/15`, `text-info-foreground`, `text-destructive` | Status indicators, alerts |
| Status lifecycle | `text-status-compiled-foreground`, `bg-status-published/10` | API/process lifecycle badges |
| Execution status | `text-status-completed-foreground`, `bg-status-failed/15` | Flow execution badges/dots |
| Icon accents | `text-accent-blue`, `text-accent-violet`, `text-accent-amber`, etc. | Decorative icon colors for visual differentiation |
| Field types | `text-type-string-foreground`, `text-type-number-foreground` | Schema field type indicators |
| Charts | `var(--color-chart-1)` through `var(--color-chart-5)` | SVG chart fills |

Available accent colors: `blue`, `violet`, `amber`, `emerald`, `red`, `purple`, `sky`, `teal`, `rose`, `orange`, `cyan`.

---

### Explicit import required

---

#### `<.badge>`

Module: `BlackboexWeb.Components.Badge`

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `variant` | `:string` | `"default"` | `default`, `secondary`, `destructive`, `outline` |
| `class` | `:string` | `nil` | Additional or override classes |

Slot: `:inner_block` (required)

For semantic status colors, pass `class={api_status_classes(...)}` directly and omit `variant`.

```heex
<.badge variant="destructive">Error</.badge>
<.badge class={api_status_classes(@api.status)}>{@api.status}</.badge>
```

---

#### `<.card>`, `<.card_header>`, `<.card_title>`, `<.card_description>`, `<.card_content>`, `<.card_footer>`

Module: `BlackboexWeb.Components.Card`

All sub-components accept `class`, `rest` (:global), and `:inner_block`.

| Component | CSS Defaults |
|-----------|-------------|
| `<.card>` | `rounded-xl border bg-card text-card-foreground shadow` |
| `<.card_header>` | `flex flex-col space-y-1.5 p-6` |
| `<.card_title>` | `text-lg font-semibold leading-none tracking-tight` |
| `<.card_description>` | `text-sm text-muted-foreground` |
| `<.card_content>` | `p-6 pt-0` |
| `<.card_footer>` | `flex items-center justify-between p-6 pt-0` |

```heex
<.card><.card_header><.card_title>Title</.card_title><.card_description>Subtitle</.card_description></.card_header><.card_content>...</.card_content></.card>
```

---

#### `<.input>` (raw, no form integration)

Module: `BlackboexWeb.Components.Input` — use ONLY without Phoenix.HTML.FormField (e.g., editor request builder). Attrs: `id`, `name`, `value`, `type`, `class`, global `rest`.

```heex
<.input type="text" name="query" placeholder="Search..." />
```

---

#### `<.label>`

Module: `BlackboexWeb.Components.Label` — attrs: `class`, global `for`.

```heex
<.label for="email">Email address</.label>
```

---

#### `<.section_heading>`

Module: `BlackboexWeb.Components.UI.SectionHeading`

Semantic heading for in-page section titles. Replaces repeated `<h2>`/`<h3>` + icon + description patterns.

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `level` | `:string` | `"h2"` | `h1`, `h2`, `h3` |
| `variant` | `:string` | `"default"` | `default`, `label` (uppercase tracked caption) |
| `tone` | `:string` | `"default"` | `default`, `muted` (forces `text-muted-foreground`) |
| `icon` | `:string` | `nil` | Hero icon name |
| `icon_class` | `:string` | `"size-4 text-muted-foreground"` | Icon CSS classes |
| `compact` | `:boolean` | `false` | Removes wrapper gap |
| `class` | `:any` | `nil` | Wrapper div classes |
| `heading_class` | `:any` | `nil` | Override heading element classes (escape hatch — prefer `level`/`variant`/`tone`) |

Slot: `:inner_block` (required), `:description` (optional)

```heex
<.section_heading>Section Title</.section_heading>
<.section_heading level="h3" icon="hero-cog-6-tooth">Settings</.section_heading>
<.section_heading>
  API Keys
  <:description>Manage access tokens for this API.</:description>
</.section_heading>
```

---

#### `<.field_label>`

Module: `BlackboexWeb.Components.UI.FieldLabel`

Label with optional icon for form-free contexts (property panels, inline editors). Replaces the repeated `<label>` + icon pattern in flow editor.

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `icon` | `:string` | `nil` | Hero icon name |
| `icon_color` | `:string` | `"text-blue-400"` | Icon color class |
| `class` | `:any` | `nil` | Additional classes |

Slot: `:inner_block` (required)

```heex
<.field_label icon="hero-code-bracket" icon_color="text-purple-400">Code</.field_label>
```

---

#### `<.inline_input>`

Module: `BlackboexWeb.Components.UI.InlineInput`

Minimal input without form wrapper. For use outside `<.form>` contexts (property panels, inline edits).

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `type` | `:string` | `"text"` | `text`, `number`, `password` |
| `value` | `:any` | `nil` | Current value |
| `placeholder` | `:string` | `nil` | Placeholder text |
| `class` | `:any` | `nil` | Additional classes |
| `rest` | global | — | `phx-blur`, `phx-change`, `phx-value-*`, etc. |

```heex
<.inline_input value={@value} phx-blur="update_field" phx-value-field="name" />
```

---

#### `<.inline_select>`

Module: `BlackboexWeb.Components.UI.InlineSelect`

Minimal select without form wrapper. For property panels and inline configuration.

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `options` | `:list` | required | List of `{label, value}` tuples |
| `value` | `:any` | `nil` | Currently selected value |
| `name` | `:string` | `nil` | Input name |
| `class` | `:any` | `nil` | Additional classes |
| `rest` | global | — | `phx-change`, `phx-value-*`, etc. |

```heex
<.inline_select options={[{"GET", "GET"}, {"POST", "POST"}]} value={@method} phx-change="set_method" />
```

---

#### `<.inline_textarea>`

Module: `BlackboexWeb.Components.UI.InlineTextarea`

Minimal textarea without form wrapper. For property panels and inline editors.

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `value` | `:any` | `nil` | Current value |
| `placeholder` | `:string` | `nil` | Placeholder text |
| `class` | `:any` | `nil` | Additional classes |
| `rest` | global | — | `phx-blur`, `phx-change`, `rows`, etc. |

```heex
<.inline_textarea value={@description} phx-blur="update_description" rows="3" />
```

---

#### `<.status_dot>`

Module: `BlackboexWeb.Components.UI.StatusDot`

Colored dot + label for entity status. Replaces the repeated `<span>` with `rounded-full bg-*` pattern.

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `status` | `:string` | required | Status key (e.g. `"active"`, `"draft"`, `"running"`, `"completed"`, `"failed"`) |

Status colors are built-in: green (active/completed/success), yellow (draft/pending/running), red (failed/error/cancelled), blue (paused), gray (default).

```heex
<.status_dot status="active" />
<.status_dot status="failed" />
```

---

#### `<.modal>`

Module: `BlackboexWeb.Components.Modal`

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `show` | `:boolean` | required | Controls visibility |
| `on_close` | `:string` | required | Event name sent on backdrop click or Escape key |
| `title` | `:string` | `nil` | Modal header text |
| `class` | `:string` | `nil` | Additional classes on the dialog panel |

Slot: `:inner_block` (required). Handles: fixed backdrop, Escape key, backdrop click, close button, `role="dialog"` + `aria-modal` (named by `title`).

```heex
<.modal show={@show_delete_modal} on_close="close_modal" title="Delete API">
  <p class="text-sm text-muted-foreground">This action cannot be undone.</p>
  <div class="mt-4 flex justify-end gap-2">
    <.button variant="outline" phx-click="close_modal">Cancel</.button>
    <.button variant="destructive" phx-click="confirm_delete">Delete</.button>
  </div>
</.modal>
```

---

#### `<.confirm_dialog>`

**File:** `ui/confirm_dialog.ex`

Replaces `window.confirm`. Use it with `BlackboexWeb.Hooks.ConfirmDialog` (see `live/AGENTS.md`).

| Attr | Type | Default |
|------|------|---------|
| `title`, `description` | string | required |
| `on_confirm` | `JS` | required: `JS.push(@confirm.event, value: @confirm.meta)` |
| `variant` | `:danger`, `:warning`, `:info` | `:warning` |
| `confirm_label`, `cancel_label` | string | `"Confirm"`, `"Cancel"` |

---

#### `<.dropdown_menu>` and sub-components

Module: `BlackboexWeb.Components.DropdownMenu`

| Component | Key Attrs |
|-----------|-----------|
| `<.dropdown_menu>` | `class` |
| `<.dropdown_menu_trigger>` | `as_tag` (default `"div"`) |
| `<.dropdown_menu_content>` | `side` (`"top"/"right"/"bottom"/"left"`, default `"bottom"`), `align` (`"start"/"center"/"end"`, default `"start"`) |
| `<.menu_item>` | `icon*`, `danger`, and what a link has: `navigate`, `patch`, `href`, `phx-click` |

Trigger uses `phx-click` + `phx-click-away` for show/hide. No JS setup needed.

```heex
<.dropdown_menu>
  <.dropdown_menu_trigger>
    <.button variant="ghost" size="icon"><.icon name="hero-ellipsis-horizontal" /></.button>
  </.dropdown_menu_trigger>
  <.dropdown_menu_content align="end">
    <.menu_item icon="hero-pencil-mini" phx-click="edit" phx-value-id={@item.id}>Edit</.menu_item>
    <.menu_item icon="hero-trash-mini" danger phx-click="delete" phx-value-id={@item.id}>Delete</.menu_item>
  </.dropdown_menu_content>
</.dropdown_menu>
```

---

#### `<.disclosure>`

Module: `BlackboexWeb.Components.UI.Disclosure`

A `<details>` section with no JS hook. The browser keeps the state, so an update of the page never closes it.

| Attr | Values |
|------|--------|
| `id` | required. A new `id` starts again from `open` |
| `title` | required |
| `open` | boolean, default `false`. Counts only when the element appears |
| `badge` | short text next to the title, such as a count |
| `class` | extra classes |

Slots: `inner_block` (required), `description`.

```heex
<.disclosure id="advanced" title="Advanced" badge="2 set">
  <:description>Most people never need these.</:description>
  ...
</.disclosure>
```

---

#### `<.spinner>`

`Spinner` — `class` (default `"size-4"`).

```heex
<.spinner class="size-6 text-primary" />
```

---

### Shared Components (`shared/`)

---

#### `<.stat_card>`

Module: `BlackboexWeb.Components.Shared.StatCard`

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `label` | `:string` | required | Metric label |
| `value` | `:any` | required | Metric value (string or number) |
| `color` | `:string` | `nil` | `"destructive"` for red value text |
| `icon` | `:string` | `nil` | Hero icon name shown before the label |
| `icon_class` | `:string` | `nil` | Icon color/size class |
| `href` | `:string` | `nil` | When present, wraps card in `<.link navigate>` with hover border |
| `class` | `:string` | `nil` | Additional card classes |

```heex
<.stat_card label="Total Requests" value="12,345" />
<.stat_card label="Error Rate" value="5.2%" color="destructive" />
<.stat_card label="APIs" value={@api_count} icon="hero-bolt" icon_class="text-accent-blue" href={~p"/apis"} />
```

---

#### `<.empty_state>`

Module: `BlackboexWeb.Components.Shared.EmptyState`

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `title` | `:string` | required | Primary empty state message |
| `description` | `:string` | `nil` | Secondary description text |
| `icon` | `:string` | `nil` | Hero icon name |
| `class` | `:string` | `nil` | Additional classes |

Slot: `:actions` — optional action buttons

```heex
<.empty_state icon="hero-bolt" title="No APIs yet" description="Create your first API.">
  <:actions><.button variant="primary" navigate={~p"/apis/new"}>New API</.button></:actions>
</.empty_state>
```

---

#### `<.progress_bar>`

Module: `BlackboexWeb.Components.Shared.ProgressBar`

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `label` | `:string` | required | Metric label |
| `used` | `:any` | required | Used amount (display value) |
| `limit` | `:any` | required | Limit amount (can be `"Unlimited"`) |
| `percentage` | `:float` | `0.0` | Fill percentage (0.0–100.0) |
| `color` | `:string` | `"bg-primary"` | Bar fill color class |
| `class` | `:string` | `nil` | Additional wrapper classes |

```heex
<.progress_bar label="API Calls" used={450} limit={1000} percentage={45.0} />
<.progress_bar label="Error Rate" used={95} limit={100} percentage={95.0} color="bg-destructive" />
```

---

#### `<.description_list>`

Module: `BlackboexWeb.Components.Shared.DescriptionList`

| Attr | Type | Default |
|------|------|---------|
| `class` | `:string` | `nil` |

Slot: `:item` — required, with `label` attr (required)

```heex
<.description_list>
  <:item label="Status"><.badge class={api_status_classes(@api.status)}>{@api.status}</.badge></:item>
  <:item label="Created">{Calendar.strftime(@api.inserted_at, "%b %d, %Y")}</:item>
</.description_list>
```

---

#### `<.bar_chart>`

Module: `BlackboexWeb.Components.Shared.Charts`

A bar for each point of one series, with clean numbers at the side and the value on hover. Plain HTML,
without JavaScript. Attrs (`*` required): `data*` (maps with `:label` and `:value`), `title`,
`format` (a function that writes a value), `color` (`var(--color-chart-1)`), `class` (the height,
`h-48`), `rest`. For semantic colors use `chart_color/1` of `StatusHelpers`.

```heex
<.bar_chart data={@daily_requests} title="Requests per day" color={chart_color(:primary)} />
<.bar_chart data={@days} title="Each day" format={&format_cost/1} class="h-52" />
```

---

#### `<.breakdown>`

Module: `BlackboexWeb.Components.Shared.Breakdown`

Where a total comes from: one row for each part, with a bar of its share of the largest one. It shows
12 rows and says how many more there are. Attrs (`*` required): `id*`, `title*`, `icon*`,
`icon_class`, `empty*`, `rows*` (maps with `:key`, `:name`, `:icon`, `:color`, `:amount`, `:value`,
`:detail` and `:path`). Slot `row_end` gets the row.

```heex
<.breakdown id="models" title="Models" icon="hero-cpu-chip" rows={@models} empty="No model answered." />
```

---

#### `<.month_nav>`

Module: `BlackboexWeb.Components.Shared.MonthNav`

Links to the month before and after, with `?month=2026-12`. It never goes to the future. Attrs
(`*` required): `month*`, `path*`. The page reads the address with `MonthNav.read_month/1`.

---

#### `<.spending_banner>`

Module: `BlackboexWeb.Components.Shared.SpendingBanner`

The layouts show it with what `Hooks.SpendingWarnings` found. Attrs (`*` required): `warnings*`
(from `LLM.spending_warnings/2`), `path*`.

---

#### `<.dashboard_nav>`

Module: `BlackboexWeb.Components.Shared.DashboardNav`

Horizontal pill tab bar for the five dashboard sections (Overview / APIs / Flows / LLM / Usage). Each tab navigates via `<.link navigate>`.

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `active` | `:atom` | required | `:overview`, `:apis`, `:flows`, `:llm`, or `:usage` |
| `base_path` | `:string` | required | Base URL prefix (e.g. `"/orgs/acme/dashboard"`) |

```heex
<.dashboard_nav active={:overview} base_path={~p"/orgs/#{@org.slug}/dashboard"} />
```

---

#### `<.editor_tab_panel>`

Module: `BlackboexWeb.Components.Shared.EditorTabPanel`

Scrollable full-height content wrapper for an editor tab. Owns vertical scroll, height, spacing rhythm, and optional max-width. Replaces repeated `<div class="p-6 overflow-y-auto h-full space-y-6">` in editor tab LiveViews.

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `max_width` | `:string` | `"none"` | `"none"`, `"3xl"`, `"4xl"`, `"5xl"` |
| `padding` | `:string` | `"default"` | `"default"` (`p-6`) or `"sm"` (`p-4`) |
| `spacing` | `:string` | `"default"` | `"default"` (`space-y-6`) or `"none"` |
| `class` | `:any` | `nil` | Additional classes |

Slot: `:inner_block` (required)

```heex
<.editor_tab_panel max_width="3xl">
  <.section_heading>API Information</.section_heading>
  ...
</.editor_tab_panel>
```

---

#### `<.form_actions>`

Module: `BlackboexWeb.Components.Shared.FormActions`

Button row for form/modal footers and card action bars. Replaces `<div class="flex gap-2 justify-end pt-4">`.

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `align` | `:string` | `"end"` | `"start"`, `"center"`, `"end"`, `"between"` |
| `spacing` | `:string` | `"default"` | `"default"` (adds `pt-4`) or `"tight"` (gap only) |
| `class` | `:any` | `nil` | Additional classes |

Slot: `:inner_block` (required)

```heex
<.form_actions>
  <.button type="button" variant="outline" phx-click="cancel">Cancel</.button>
  <.button type="submit" variant="primary">Save</.button>
</.form_actions>

<.form_actions align="between">
  <.button variant="destructive" phx-click="delete">Delete</.button>
  <.button variant="primary" phx-click="save">Save</.button>
</.form_actions>
```

---

#### `<.list_row>`

Module: `BlackboexWeb.Components.Shared.ListRow`

Horizontal flex row for list items (members, audit log entries, link rows). `justify-between` layout with optional border. Pair with `<.panel variant="divided" padding="none">` for divided lists.

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `bordered` | `:boolean` | `true` | Renders `rounded border` around the row |
| `compact` | `:boolean` | `false` | Reduces vertical padding |
| `class` | `:any` | `nil` | Additional classes |

Slot: `:inner_block` (required)

```heex
<.list_row :for={member <- @members}>
  <span>{member.email}</span>
  <.badge>{member.role}</.badge>
</.list_row>

<%# Divided list (no individual borders) %>
<.panel variant="divided" padding="none">
  <.list_row :for={log <- @logs} bordered={false}>
    <span>{log.action}</span>
    <span class="text-xs">{log.at}</span>
  </.list_row>
</.panel>
```

---

#### `<.markdown>`

**File:** `shared/markdown.ex`

Markdown written by users or by AI, as safe HTML. Never call `raw/1` with
Markdown somewhere else.

| Attr | Type | Default |
|------|------|---------|
| `content` | string | `nil` |
| `class` | string | `"chat-markdown text-xs leading-relaxed"` |
| `breaks` | boolean | `false`. Keeps each line, for a text that a person wrote without knowing Markdown |

---

#### `<.document>`

**File:** `shared/markdown.ex`

A text to read as a page: titles that a link can point to, notes (`> [!TIP]`) and Mermaid diagrams.
Attrs (`*` required): `id*`, `content`. `Markdown.headings/1` gives its titles, for a list of them
on the side. Its styles are `.document-markdown` in `app.css`.

---

#### `<.switch>`

Module: `BlackboexWeb.Components.UI.Switch`

On/off switch for something that changes at once, without a save button.
Attrs (`*` required, `:` slot): `checked*`, `label*`, `class`, `rest`.

```heex
<div class="flex gap-4">
  <.switch checked label="Pause" phx-click="toggle" />
  <.switch checked={false} label="Resume" phx-click="toggle" />
  <.switch checked disabled label="Locked" />
</div>
```

#### `<.drawer>`

Module: `BlackboexWeb.Components.Shared.Drawer`

Panel that opens beside the canvas of an editor, with a header and a body that scrolls.
Attrs (`*` required, `:` slot): `title*`, `icon`, `icon_class`, `icon_style`, `on_close*`, `on_back`, `on_expand`, `expanded`, `body_class`, `rest`, `:note`, `:inner_block*`.

```heex
<div class="flex h-72 justify-end">
  <.drawer title="History" icon="hero-clock" on_close="close" on_expand="expand">
    <p class="text-sm">Anything goes here.</p>
  </.drawer>
</div>
```

#### `<.choice_tiles>`

Module: `BlackboexWeb.Components.Shared.ChoiceTiles`

Tiles with an icon, to choose one of a few options that deserve a picture.
Attrs (`*` required, `:` slot): `options*`, `selected*`, `event*`, `field*`, `label*`, `cols` (`"2"` to `"6"`).

```heex
<.choice_tiles
  options={[
    {:hourly, "Hourly", "hero-clock"},
    {:daily, "Daily", "hero-sun"},
    {:weekly, "Weekly", "hero-calendar"}
  ]}
  selected={:daily}
  event="change"
  field="kind"
  label="Repeat"
/>
```

#### `<.permission_list>`

Module: `BlackboexWeb.Components.Shared.PermissionList`

A list of things to allow. What is allowed shows a second option (`nil` hides it) and its `:choices`: what exactly it allows. The events get `type` and `id`, and the one of a choice also `value`.
Attrs (`*` required, `:` slot): `items*` (`:type`, `:id`, `:name`, `:description`, `:icon`, `:color`, `:checked`, `:option`, `:choices` with `:value`, `:label`, `:checked`), `event*`, `option_event*`, `choice_event`, `option_label*`, `:empty*`.

```heex
<.permission_list items={@tools} event="toggle_tool" option_event="toggle_tool_approval" option_label="Ask a person first">
  <:empty>There is nothing to allow yet.</:empty>
</.permission_list>
```

#### `<.data_view>`

Module: `BlackboexWeb.Components.Shared.DataView`

Data for people to read: one line for each field. Lists and nested objects show as JSON.
Attrs (`*` required, `:` slot): `data*`, `class`.

```heex
<.data_view data={%{"customer" => "Ana", "total" => 90}} />
```

#### `<.toggle_grid>`

Module: `BlackboexWeb.Components.Shared.ToggleGrid`

A grid of small values that turn on and off, such as hours or days.
Attrs (`*` required, `:` slot): `options*`, `selected*`, `event*`, `field*`, `cols`, `icon`, `icon_class`.

```heex
<.toggle_grid
  options={[{1, "Mon"}, {2, "Tue"}, {3, "Wed"}, {4, "Thu"}, {5, "Fri"}, {6, "Sat"}, {0, "Sun"}]}
  selected={[1, 3]}
  event="change"
  field="weekdays"
  cols="7"
/>
```

#### `<.form_section>`, `<.form_choice>`

Module: `BlackboexWeb.Components.Shared.FormSection`

Parts of a long form: the title at the left and the fields at the right.
Attrs (`*` required, `:` slot): `title*`, `icon*`, `icon_class`, `:inner_block*`, `label*`, `:actions`.

```heex
<.panel variant="divided" padding="none">
  <.form_section title="Time zone" icon="hero-globe-alt" icon_class="text-accent-sky">
    <.form_choice label="Where">
      <.inline_input name="timezone" value="Europe/Lisbon" />
    </.form_choice>
  </.form_section>
  <.form_section title="Notes" icon="hero-pencil">
    <.inline_input name="notes" value="" placeholder="Anything" />
  </.form_section>
</.panel>
```

#### `<.hint>`

Module: `BlackboexWeb.Components.Shared.Hint`

A short line of help, warning or error next to what it is about.
Attrs (`*` required, `:` slot): `tone`, `icon`, `class`, `rest`, `:inner_block*`.

```heex
<div class="space-y-2">
  <.hint>The time follows daylight saving.</.hint>
  <.hint icon="hero-globe-alt-mini">Lisbon</.hint>
  <.hint tone="warning">Months without that day are skipped.</.hint>
  <.hint tone="error">Choose a time zone of the list.</.hint>
</div>
```

#### `<.value_field>`

Module: `BlackboexWeb.Components.Shared.ValueField`

A field for a value whose type comes from data. Types: the ones of `Blackboex.Tables.Column`,
and `email`, `list` (one in each line) and `files` for forms. `<.value_input>` is only the input.
`ValueField.from_inputs/2` reads what a whole form sent. `ValueField.errors_after_change/2` takes
out the error of the field that just changed.
Attrs (`*` required, `:` slot): `id*`, `name*`, `type*`, `label*`, `value`, `options`, `required`, `help`, `error`, `pills` (few options as buttons), `upload` (of a field of files, from `BlackboexWeb.FileUploads`), `on_remove` (event that clears the file that is saved), `:icon`.

```heex
<.value_field id="f-name" name="f[name]" type="text" label="Name" required />
<.value_field id="f-plan" name="f[plan]" type="choice" label="Plan" options={["Free", "Pro"]} />
<.value_field id="f-since" name="f[since]" type="date" label="Since" help="The first order" />
<.value_field id="f-age" name="f[age]" type="number" label="Age" value="x" error="must be a number" />
```

#### `<.file_chip>`

Module: `BlackboexWeb.Components.Shared.FileChip`

A file inside a text, a row or a message, from its reference (`Files.reference/1`). A click opens
it, and an image shows itself. `<.file_chips>` has many, `<.file_picture>` is only the picture, and
`kind_look/1` gives the name, the icon and the color of a kind.
Attrs (`*` required): `file*`, `path` (function that receives the reference; by default the address
for the people of the project), `size` (`"sm"`, `"md"`), `class`.

```heex
<.file_chip file={@file} size="sm" />
<.file_chips files={@files} path={&FileAccess.signed_path(&1, @project_id)} />
```

#### `<.file_drop>`

Module: `BlackboexWeb.Components.Shared.FileDrop`

Where a person drops files or chooses them, inside a form with `phx-change`. It shows the chosen
ones, their progress and what is wrong with each one. The event `cancel_file` goes to
`FileUploads.cancel/2`. `<.chosen_files>` is only the list. The input always stays in the page,
because the browser sends the files from it.
Attrs (`*` required): `upload*` (from `BlackboexWeb.FileUploads.allow/4`), `hint`, `compact`, `invalid`.

```heex
<form id="add-files" phx-change="choose_file" phx-submit="choose_file">
  <.file_drop upload={@uploads.files} />
</form>
```

#### `<.thing_list>`

Module: `BlackboexWeb.Components.Shared.ThingList`

The screen of a list, from `@list` of `BlackboexWeb.Hooks.ThingList`: header, search, filters, order, cards,
pages and dialogs. An empty list shows `<.start_points>`. See "A list of things" in `live/AGENTS.md`.
Attrs (`*` required, `:` slot): `list*`, `:card` (gets the thing), `:body` (in place of the cards, for a list with
another shape, such as the tree of pages).

#### `<.thing_card>`

Module: `BlackboexWeb.Components.Shared.ThingCard`

A thing in its list. The whole card opens it (`Things.path/3`), and the menu has what the person can do with it.
Attrs (`*` required, `:` slot): `list*`, `thing*`, `allowed` (when it is not the same for the whole list),
`color` (when it is not the one of the area), `class`, `:preview*` (a picture of what is inside), `:subtitle`,
`:status`, `:inner_block`, `:footer`, `:menu` (more `<.menu_item>`). A link inside the card needs `relative z-10`,
or the link of the card covers it. `<.thing_menu>` is only the menu, `<.preview_area>` the colored place of a
picture and `<.preview_sheet>` a sheet of paper in it.

#### `<.thing_header>`

Module: `BlackboexWeb.Components.Shared.ThingHeader`

The header of the screen of one thing, the same for every kind: back to the list, the name, `:badge` (how it is) and
`:actions`. The name is the live component `ThingSwitcher`, a search to go to another thing of the same kind, so a
page has only one of these headers. Screens under a thing (its tests, its columns) use `<.page_header back_path=...>`.
Attrs (`*` required, `:` slot): `kind*`, `thing*`, `scope*`, `:badge`, `:actions`.

#### `<.header_action>`

Module: `BlackboexWeb.Components.Shared.Page`

Something to do in a header. Only the icon shows when the window is not wide.
Attrs (`*` required): `icon*`, `label*`, `color` (class of the icon), `on` (what it opens is open), and the ones of a
button or a link.

#### Pictures

Module: `BlackboexWeb.Components.Shared.Pictures`

What is inside a thing, drawn small: `<.flow_picture>` (the steps and their lines), `<.api_picture>` (how to call it
and what it gives), `<.code_picture>`, `<.page_picture>` and `<.paper_picture>` (the page alone). `excerpt/1` is the
first text of a page. `<.table_picture>` (`TableFormat`) and `<.documents_picture>` (`Documents`) are the ones of a
table and of a collection. The cards of the lists and the ways to start use the same pictures.

#### `<.start_points>`

Module: `BlackboexWeb.Components.Shared.StartPoints`

The ways to start a thing of a kind, from `BlackboexWeb.Starters`, with their categories.
Attrs (`*` required, `:` slot): `kind*`, `base*` (address of the list), `category`, `params` (to keep in the links),
`all` (every one, and not only the first ones), `:inner_block` (other ways to start).

#### `<.page_tree>` and `<.found_pages>`

Module: `BlackboexWeb.Components.Pages.PageTree`

The pages of a project, one inside the other, to open, to drag and to change from a menu; and the ones that a search
found, each one with where it is. Used by `PageLive.Index`.

#### `<.link_tabs>`

Module: `BlackboexWeb.Components.Shared.LinkTabs`

Tabs that are pages: each one is a link. For tabs inside a page use underline_tabs.
Attrs (`*` required): `tabs*`, `active*`, `size`.

```heex
<.link_tabs
  active={:design}
  size="sm"
  tabs={[
    %{key: :design, label: "Design", icon: "hero-paint-brush", path: "#"},
    %{key: :answers, label: "Answers", icon: "hero-inbox", path: "#", count: 12}
  ]}
/>
```

#### `<.filter_tabs>`

Module: `BlackboexWeb.Components.Shared.FilterTabs`

Filters of a list, each with an icon and how many it has. Each one is a `patch` link, so the address
keeps the choice. They take the whole width: for pages use `link_tabs`.
Attrs (`*` required): `filters*` (maps with `:key`, `:label`, `:icon`, `:icon_class`, `:count`, `:path`), `active*`, `label*`.

```heex
<.filter_tabs
  label="Filter by status"
  active="failed"
  filters={[
    %{key: "all", label: "All", icon: "hero-queue-list-mini", icon_class: "text-accent-sky", count: 42, path: "#all"},
    %{key: "failed", label: "Failed", icon: "hero-x-circle-mini", icon_class: "text-accent-red", count: 3, path: "#failed"}
  ]}
/>
```

#### `<.copy_link>`

Module: `BlackboexWeb.Components.Shared.CopyLink`

An address to share: read it, copy it with a click, or open it in another tab.
Attrs (`*` required): `url*`, `label`, `open`, `class`, `rest`.

```heex
<.copy_link url="https://example.com/f/abc" class="max-w-md" />
<.copy_button url="https://example.com/f/abc" />
```

#### `<.activity_feed>`

Module: `BlackboexWeb.Components.Shared.ActivityFeed`

Who did what, one day after another. Each entry reads as a sentence.
Attrs (`*` required): `days*`, a list of `{label, entries}`. An entry has `:id`, `:icon`, `:color` (of `<.icon_badge>`),
`:who`, `:words`, `:name`, `:detail`, `:place`, `:time` and `:title`. The ones without a value are `nil`.

```heex
<.activity_feed days={[{"Today", @entries}]} />
```

#### `<.qr_code>`

Module: `BlackboexWeb.Components.Shared.QrCode`

A QR code made here, without a dependency (`BlackboexWeb.QrCode`). It is always dark on white, because phones read
that better. Attrs (`*` required): `text*` (at most 230 bytes), `label*`, `class`.

```heex
<.qr_code text="https://example.com/f/abc" label="Address of the form" />
```

#### `<.mini_bars>`

Module: `BlackboexWeb.Components.Shared.MiniBars`

A small chart for a card: one bar for each day, without axes. The color is the text color.
Attrs (`*` required): `values*`, `label*`, `class`.

```heex
<.mini_bars values={[0, 2, 5, 3, 0, 8, 6]} label="Answers in each day" class="text-accent-violet" />
```

#### `<.pager>`

Module: `BlackboexWeb.Components.Shared.Pager`

Previous and next, under a long list. It is not there when everything fits in one page.
Attrs (`*` required): `page*`, `pages*`, `path*`.

```heex
<.pager page={2} pages={5} path={fn page -> "#page-#{page}" end} />
```

#### `<.color_swatches>`

Module: `BlackboexWeb.Components.Shared.ColorSwatches`

Chooses the color of a page for people. scope_class/1 paints all that is inside with it.
Attrs (`*` required): `colors*`, `selected*`, `event*`, `field`, `label`.

```heex
<.color_swatches colors={~w(blue violet teal amber)} selected="violet" event="choose" />
<div class={scope_class("violet")}><.button variant="primary">Its color</.button></div>
```

`css_color(color)` is the same color for a page without our CSS.

#### `<.site_preview>`

Module: `BlackboexWeb.Components.Shared.SitePreview`

The site of somebody else in a small window, to show where something of ours goes. `<.site_lines>` is the same site in the whole page.
Attrs (`*` required, `:` slot): `address*`, `class`, `:inner_block` (in the text), `:corner`.

```heex
<.site_preview address="https://shop.example">
  <:corner><.button variant="primary" size="compact">In the corner</.button></:corner>
</.site_preview>
```

### Pages for people (`components/interfaces/`)

| Component | Module | Use |
|---|---|---|
| `<.public_frame>`, `<.sheet>`, `<.notice>`, `<.made_with>` | `PublicFrame` | The look of every page for people outside: its color, the sheet with a title, and a message in the place of the content |
| `<.closed_door>` | `PublicFrame` | The whole page for who cannot come in (`state`: `:missing`, `:log_in`, `:forbidden`) |
| `<.chat_view>` | `ChatView` | A chat as the person sees it: the public page and the preview (`preview`). It fills the height of its parent. An answer with `sources` has its documents below it, and `writing` (`%{id, text}`) is the one that the AI writes now |
| `<.chat_turns>` | `ChatView` | Only the messages and the answers. `:after_turn` adds more about each one, for the project |
| `<.result_view>` | `ResultView` | What a flow gave: a text to read, or data |
| `<.form_view>` | `FormView` | A form as the person who answers sees it: the public page and the preview (`preview`) |
| `<.form_field_editor>` | `FormFieldEditor` | The label, type, help and visibility of each field, inside the form of the editor |
| `<.form_settings>`, `<.chat_settings>` | `FormSettings`, `ChatSettings` | The sections of the editor that only one kind has |
| `<.embed_settings>`, `<.embed_preview>` | `EmbedSettings` | The section of the editor to put a page inside another site, and how it looks there |
| `<.page_picture>` | `PagePicture` | A small drawing of a form or a chat, for its card |
| `<.use_stats>`, `<.no_uses>`, `<.flow_status>` | `Uses` | How much a page is used, what to do when nobody did, and what the flow did with one use |
| `<.interface_status>`, `<.access_label>` | `InterfaceStatus` | If people can use a published page now, and who can open it |

#### `<.how_to>`

Module: `BlackboexWeb.Components.Shared.HowTo`

One way to use something: in a flow, with an agent, in a chat. Put several in a drawer, with the same `icon` as the screen of each one.
Attrs (`*` required, `:` slot): `icon*`, `color*` (of `icon_badge`), `title*`, `:inner_block*`.

```heex
<.how_to icon="hero-arrow-path" color="violet" title="In a flow">
  Add the step Documents and choose this collection.
</.how_to>
```

#### `<.outcome>`

Module: `BlackboexWeb.Components.Shared.Outcome`

How something ended, in one look. For a short message use `<.alert_banner>`.
Attrs (`*` required, `:` slot): `tone` (`success`, `error`, `warning`, `ai`, `default`), `icon*`, `busy`, `title*`, `rest`, `:inner_block`, `:actions`.

```heex
<div class="max-w-md space-y-3">
  <.outcome tone="success" icon="hero-check" title="The flow works now">
    It went to the end with the input that failed.
  </.outcome>
  <.outcome tone="error" icon="hero-exclamation-triangle" title="This execution failed">
    The service did not answer.
    <:actions>
      <.button size="sm">Run again</.button>
    </:actions>
  </.outcome>
  <.outcome tone="warning" icon="hero-hand-raised" title="It stopped before a call">
    There is no saved answer for it.
  </.outcome>
  <.outcome tone="ai" icon="hero-arrow-path" busy title="Testing the fix" />
</div>
```

#### `<.text_diff>`

Module: `BlackboexWeb.Components.Shared.TextDiff`

The lines that changed in a text. Long parts without changes are folded.
Attrs (`*` required): `lines*` (`{:eq | :ins | :del, lines}` in order, from `Blackboex.Flows.changes/2`), `class`, `rest`.

```heex
<.text_diff lines={[
  {:eq, ["name = input[\"name\"]"]},
  {:del, ["raise \"no mailbox\""]},
  {:ins, ["{%{\"to\" => input[\"email\"]}, state}"]}
]} />
```

#### `<.link_tile>`

Module: `BlackboexWeb.Components.Shared.LinkTile`

A card that is a link: a picture, a title and a line that says what comes next.
Attrs (`*` required, `:` slot): `navigate*`, `title*`, `description`, `dashed`, `rest`, `:media*`.

```heex
<div class="grid gap-3 sm:grid-cols-2">
  <.link_tile navigate="/showcase" title="Every morning" description="A report at 09:00">
    <:media><.icon_badge icon="hero-sun" color="accent-amber" size="md" /></:media>
  </.link_tile>
  <.link_tile navigate="/showcase" title="Add a schedule" dashed>
    <:media><.icon_badge icon="hero-plus" size="md" /></:media>
  </.link_tile>
</div>
```

#### `<.item_picker>`

Module: `BlackboexWeb.Components.Shared.ItemPicker`

Chooses one item of a long list by its name.
Attrs (`*` required, `:` slot): `id*`, `items*`, `selected`, `search`, `placeholder`, `icon*`, `color`, `locked`, `on_search`, `on_pick`, `on_change`.

```heex
<.item_picker
  id="picker-list"
  items={[
    %{id: "1", name: "Lead Scoring", description: "Scores a contact"},
    %{id: "2", name: "Data Pipeline", description: "Moves data each night"}
  ]}
  placeholder="Search flows"
  icon="hero-arrow-path"
  color="accent-violet"
/>
```

#### `<.clock_dial>`, `<.week_strip>`

Module: `BlackboexWeb.Components.Shared.ClockDial`

Hours of the day and days of the week at a glance.
Attrs (`*` required, `:` slot): `hours*`, `icon*`, `class`, `days*`.

```heex
<div class="flex gap-6">
  <.clock_dial hours={[9]} icon="hero-sun" />
  <.clock_dial hours={Enum.to_list(9..17)} icon="hero-calendar" class="text-accent-cyan" />
  <.clock_dial hours={[8, 20]} icon="hero-clock" class="text-muted-foreground" />
</div>
```

#### `<.day_timeline>`

Module: `BlackboexWeb.Components.Shared.DayTimeline`

The next 24 hours, with a lane for each thing and a mark for each time something happens.
Attrs (`*` required, `:` slot): `lanes*`, `now*`, `local_now*`, `icon*`, `icon_class`, `class`.

```heex
<.day_timeline
  now={~U[2026-01-05 12:00:00Z]}
  local_now={~N[2026-01-05 09:00:00]}
  icon="hero-arrow-path-micro"
  class="text-accent-cyan"
  lanes={[
    %{name: "Every 5 minutes", marks: [], full: true},
    %{name: "Backup", marks: [{~U[2026-01-06 05:30:00Z], "02:30"}], full: false}
  ]}
/>
```

#### `<.status_strip>`

Module: `BlackboexWeb.Components.Shared.StatusStrip`

The last results of something that repeats, one bar for each.
Attrs (`*` required, `:` slot): `items*`, `size`.

```heex
<.status_strip items={[
  %{status: "completed", title: "Completed · Jan 4, 09:00", path: "/showcase"},
  %{status: "failed", title: "Failed · Jan 5, 09:00", path: "/showcase"},
  %{status: "completed", title: "Completed · Jan 6, 09:00", path: "/showcase"}
]} />
```

#### `<.day_calendar>`

Module: `BlackboexWeb.Components.Shared.DayCalendar`

A calendar of the next weeks with some days lit.
Attrs (`*` required, `:` slot): `today*`, `lit*`, `weeks`, `class`.

```heex
<div class="max-w-xs">
  <.day_calendar today={~D[2026-01-06]} lit={&(Date.day_of_week(&1) == 1)} class="text-accent-cyan" />
</div>
```

#### `<.upcoming_list>`

Module: `BlackboexWeb.Components.Shared.UpcomingList`

What comes next, in order.
Attrs (`*` required, `:` slot): `items*`, `class`.

```heex
<div class="max-w-xs">
  <.upcoming_list items={[{"Today, 18:00", "in 2 h"}, {"Tomorrow, 09:00", "in 17 h"}]} />
</div>
```

#### `<.page>` and `<.page_section>`

Module: `BlackboexWeb.Components.Shared.Page`

Page-level layout primitives. `<.page>` wraps the entire LiveView content with `space-y-6`. `<.page_section>` groups subsections with configurable spacing.

`<.page>` attrs: `class`, global `rest`. Slot: `:inner_block`.

`<.page_section>` attrs:

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `spacing` | `:string` | `"default"` | `"tight"` (`space-y-3`), `"default"` (`space-y-4`), `"loose"` (`space-y-6`) |
| `class` | `:any` | `nil` | Additional classes |

```heex
<.page>
  <.header>...</.header>
  <.page_section>
    <.card>...</.card>
    <.card>...</.card>
  </.page_section>
</.page>
```

---

#### `<.panel>`

Module: `BlackboexWeb.Components.Shared.Panel`

Lightweight flat panel for internal sections. Visually distinct from `<.card>`: no shadow, `rounded-lg` (not `rounded-xl`). Use `<.card>` for top-level containers, `<.panel>` for compact internal groupings.

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `variant` | `:string` | `"default"` | `"default"` (border bg-card), `"dashed"`, `"muted"` (softer bg), `"highlighted"` (success-tinted), `"divided"` (divide-y, for list rows) |
| `padding` | `:string` | `"default"` | `"none"`, `"sm"` (`p-3`), `"default"` (`p-4`), `"lg"` (`p-8`) |
| `class` | `:any` | `nil` | Additional classes |

Slot: `:inner_block` (required)

```heex
<.panel>
  <p class="text-sm">Content inside a flat panel</p>
</.panel>

<.panel variant="divided" padding="none">
  <.list_row :for={item <- @items} bordered={false}>...</.list_row>
</.panel>

<.panel variant="highlighted" padding="sm">
  <.badge class={api_status_classes("published")}>Published</.badge>
</.panel>
```

---

#### `<.playground_editor_field>`

Module: `BlackboexWeb.Components.Shared.PlaygroundEditorField`

Elixir code editor for Playgrounds, backed by the `PlaygroundEditor` JS hook. Provides keyboard shortcuts (Cmd+Enter to run, Cmd+S to save, Cmd+Shift+F to format), debounced sync, and server-driven completion. **Use instead of `<.code_editor_field>` in playground views.**

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `id` | `:string` | required | DOM id for the hook |
| `value` | `:any` | required | Initial code content |
| `max_height` | `:string` | `"max-h-full"` | Max-height Tailwind class on the CodeMirror editor |
| `height` | `:string` | `nil` | Fixed height (e.g. `"100%"`, `"400px"`) |
| `style` | `:string` | `nil` | Inline style escape hatch |
| `class` | `:any` | `nil` | Additional wrapper classes |

```heex
<.playground_editor_field id="pg-editor" value={@playground.code} height="100%" />
```

---

#### `<.stat_chip>`

Module: `BlackboexWeb.Components.Shared.StatChip`

Inline bordered chip showing a key-value pair with an optional icon. Use for metadata rows (duration, node count, run ID, etc.).

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `label` | `:string` | required | Label text |
| `value` | `:any` | required | Value text |
| `icon` | `:string` | `nil` | Hero icon name |
| `icon_class` | `:string` | `nil` | Icon color/size override |
| `class` | `:any` | `nil` | Additional classes |

```heex
<.stat_chip icon="hero-clock" label="Duration" value="1.2s" />
<.stat_chip icon="hero-squares-2x2" label="Nodes" value="5" />
```

---

#### `<.stat_grid>`

Module: `BlackboexWeb.Components.Shared.StatGrid`

Responsive grid for stat card rows. Always 1 column on mobile, 2 at `sm`, up to N at `lg`. Replaces repeated `<div class="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">`.

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `cols` | `:string` | `"4"` | Max lg columns: `"2"`, `"3"`, `"4"`, `"5"` |
| `gap` | `:string` | `"4"` | Gap size: `"3"`, `"4"`, `"6"` |
| `class` | `:any` | `nil` | Additional classes |

Slot: `:inner_block` (required)

```heex
<.stat_grid cols="4">
  <.stat_card label="Calls" value="1.2k" />
  <.stat_card label="Errors" value="3" />
  <.stat_card label="Latency" value="42ms" />
  <.stat_card label="Success" value="99.7%" />
</.stat_grid>
```

---

#### `<.tiptap_editor_field>`

Module: `BlackboexWeb.Components.Shared.TiptapEditorField`

WYSIWYG rich text block editor backed by the `TiptapEditor` JS hook. Supports slash commands and bubble menus. **Use for page/doc content editing; use `<.code_editor_field>` for code.**

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `id` | `:string` | required | DOM id for the hook |
| `value` | `:string` | `""` | Initial HTML/JSON content |
| `readonly` | `:boolean` | `false` | Disables editing |
| `event` | `:string` | `nil` | LiveView event name for content changes |
| `field` | `:string` | `nil` | Field key sent in event payload |
| `placeholder` | `:string` | `"Type '/' for commands..."` | Editor placeholder text |
| `class` | `:any` | `nil` | Additional wrapper classes |

```heex
<.tiptap_editor_field id="page-editor" value={@page.content} event="content_changed" field="content" />
```

---

#### `<.underline_tabs>`

Module: `BlackboexWeb.Components.Shared.UnderlineTabs`

Underline-style tab bar (border-bottom indicator) for switching between content panels via `phx-click`. Supports optional badge counts on tabs.

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `tabs` | `:list` | required | List of `{id, label}` tuples or `{id, label, badge}` triples |
| `active` | `:string` | required | Currently active tab id |
| `click_event` | `:string` | required | Event name sent on tab click (with `phx-value-tab={id}`) |
| `class` | `:string` | `nil` | Additional wrapper classes |

```heex
<.underline_tabs
  tabs={[{"overview", "Overview"}, {"keys", "Keys", length(@api_keys)}, {"logs", "Logs"}]}
  active={@active_tab}
  click_event="set_tab"
/>
```

---

### Editor Components (`editor/`)

Used exclusively in the API editor LiveView.

---

#### `<.command_palette>`

Module: `BlackboexWeb.Components.Editor.CommandPalette`

| Attr | Type | Default |
|------|------|---------|
| `open` | `:boolean` | `false` |
| `query` | `:string` | `""` |
| `api` | `:map` | required |
| `selected_index` | `:integer` | `0` |

---

#### `<.validation_dashboard>`

Module: `BlackboexWeb.Components.Editor.ValidationDashboard`

| Attr | Type | Default |
|------|------|---------|
| `report` | `:map` | `nil` |
| `loading` | `:boolean` | `false` |

The `report` map must have: `overall` (`:pass`/`:fail`), `compilation`, `format`, `credo`, `tests` (`:pass`/`:fail`/`:skipped`/`:warn`), plus `compilation_errors`, `format_issues`, `credo_issues`, `test_results` lists.

---

#### `<.status_bar>`

Module: `BlackboexWeb.Components.Editor.StatusBar`

| Attr | Type | Default |
|------|------|---------|
| `versions` | `:list` | `[]` |
| `selected_version` | `:map` | `nil` |

---

#### `<.code_viewer>`

Module: `BlackboexWeb.Components.Editor.CodeViewer`

Server-side Makeup syntax highlighting with line numbers. Dark theme (`#1e1e2e`).

| Attr | Type | Default |
|------|------|---------|
| `code` | `:string` | required |
| `label` | `:string` | `nil` |
| `class` | `:string` | `nil` |

```heex
<.code_viewer code={@api.code} label="Code" class="h-full" />
```

---

#### `<.code_label>`

Module: `BlackboexWeb.Components.Editor.CodeLabel`

Micro-label for code block language/type indicators (e.g. "elixir", "json"). Two variants: `default` (muted foreground) and `dark` (for dark editor backgrounds).

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `variant` | `:string` | `"default"` | `"default"` or `"dark"` |
| `class` | `:any` | `nil` | Additional classes |

Slot: `:inner_block` (required)

```heex
<.code_label>elixir</.code_label>
<.code_label variant="dark">json</.code_label>
```

---

#### `<.save_indicator>`

Module: `BlackboexWeb.Components.Editor.SaveIndicator`

Tiny inline auto-save state indicator. Shows "Saved" (muted), "Saving..." (amber), or "Unsaved" (amber).

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `status` | `:atom` | `:saved` | `:saved`, `:saving`, or `:unsaved` |

```heex
<.save_indicator status={@save_status} />
```

---

#### `<.agent_chat>`

Module: `BlackboexWeb.Components.Editor.AgentChat`

Single parameterized AI chat panel for the streaming-message agent families — **Flow**, **Page**, and **Playground**. Picks the title/icon/timeline id/placeholder/empty-state copy from `variant`, then composes the shared `<.agent_chat_panel>` shell + `<.basic_timeline>` (message bubbles, streaming block, thinking indicator, submit form, optional `LlmNotConfiguredBanner`). Replaces the former `flow_chat_panel` / `page_chat_panel` / `playground_chat_panel` wrappers.

The API chat (`ChatPanel` LiveComponent) is NOT routed through this component — its timeline is a family-specific surface with grouped tool steps, pending-edit review, quick actions, and a run summary. It composes `<.agent_chat_panel>` directly.

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `variant` | `:atom` | required | `:flow`, `:page`, or `:playground` — selects title/icon/timeline id/placeholder/empty copy |
| `messages` | `:list` | required | List of `%{role, content}` maps (role: `"user"`, `"assistant"`, `"system"`) |
| `input` | `:string` | `""` | Current input value |
| `loading` | `:boolean` | `false` | Shows thinking/streaming indicator |
| `current_stream` | `:string` | `nil` | Streaming tokens in progress |
| `current_stream_mode` | `:atom` | `nil` | Flow only: `:edit` streams code, `:explain` streams markdown |
| `cancelable` | `:boolean` | `false` | Shows the shared cancel button while `loading` when a backend run id exists |
| `llm_configured?` | `:boolean` | `true` | Shows the `LlmNotConfiguredBanner` when `false` |
| `configure_url` | `:string` | `nil` | Link target for the not-configured banner |

Timeline ids by variant: `#flow-chat-timeline`, `#page-chat-timeline`, `#playground-chat-timeline`.

Events consumed from parent: `"send_chat"` (form submit, `"message"` field), `"chat_input_change"` (form change), `"new_chat"` (header button), `"cancel_chat"` (cancel button when `cancelable`).

```heex
<.agent_chat
  variant={:playground}
  messages={@chat_messages}
  input={@chat_input}
  loading={@chat_loading}
  cancelable={not is_nil(@current_run_id)}
  current_stream={@current_stream}
  llm_configured?={@llm_configured?}
  configure_url={@configure_url}
/>
```

---

#### LiveComponents (rendered with `<.live_component>`)

| Component | Module | Required assigns |
|-----------|--------|-----------------|
| ChatPanel | `BlackboexWeb.Components.Editor.ChatPanel` | `events`, `streaming_tokens`, `loading`, `run`, `input`, `template_type` |
| ArtifactReviewBar | `BlackboexWeb.Components.Editor.ArtifactReviewBar` | `proposal` (slot `:actions` for more buttons) |
| RequestBuilder | `BlackboexWeb.Components.Editor.RequestBuilder` | `method`, `url`, `loading`, `active_tab`, `params`, `headers`, `body_json`, `body_error`, `api_key` |
| ResponseViewer | `BlackboexWeb.Components.Editor.ResponseViewer` | `response`, `loading`, `error`, `violations`, `response_tab` |

---

### New Shared Components (explicit import required)

---

#### `<.code_editor_field>`

Module: `BlackboexWeb.Components.Shared.CodeEditorField`

Wrapper for the CodeMirror `phx-hook="CodeEditor"` pattern. **All CodeMirror editors MUST use this component.**

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `id` | `:string` | required | DOM id for the editor |
| `value` | `:any` | required | Content to display |
| `language` | `:string` | `"json"` | Syntax language |
| `readonly` | `:boolean` | `true` | Whether editor is read-only |
| `minimal` | `:boolean` | `true` | Minimal UI mode |
| `max_height` | `:string` | `"max-h-96"` | Max height class for cm-editor. Pass `""` when using fixed `height` |
| `event` | `:string` | `nil` | LiveView event name for changes |
| `field` | `:string` | `nil` | Field identifier for event payload |
| `class` | `:any` | `nil` | Additional CSS classes |
| `height` | `:string` | `nil` | Fixed pixel/viewport height (e.g. `"240px"`, `"35vh"`) — preferred over `style` |
| `style` | `:string` | `nil` | Inline style escape hatch (prefer `height` attr) |

---

#### `<.plain_key_banner>`

Module: `BlackboexWeb.Components.Shared.PlainKeyBanner`

One-time API key display banner with copy-friendly code block and dismiss button.

| Attr | Type | Default | Description |
|------|------|---------|-------------|
| `plain_key` | `:string` | required | The API key to display |

---

### Updated Components

- **`<.stat_card>`** — added `href` attr (optional). When present, wraps card in a `<.link navigate={}>` with hover border.
- **`<.badge>`** — added `variant="status"`, `size="xs"`, and semantic variants `success`, `warning`, `info`.
- **`<.button>`** — added variants `success`, `info`, `ghost-dark`, `outline-destructive`; sizes `compact`, `pill`, `micro`, `icon-sm`, `icon-xs`, `list-item`.
- **`<.card_content>`** — added `standalone` boolean (restores top padding when no card_header), `size="compact"`.
- **`<.card_header>`** — added `size="compact"` (tighter padding for dense layouts).
- **`<.card_title>`** — added `size="label"` (small uppercase tracking style).
- **DashboardHelpers** — added `format_latency/1`, extended `format_duration/1` to handle minutes (>60s).

### New Components

- **`<.inline_code>`** — `shared/inline_code.ex` — inline code display with `default` and `block` variants.
- **`<.action_row>`** — `ui/action_row.ex` — horizontal row with `title`/`description`/`action` slots for danger-zone and settings rows. Variants: `default`, `destructive`. Explicit import: `BlackboexWeb.Components.UI.ActionRow`.

### Updated Components (Round 7)

- **`<.alert_banner>`** — added variants `neutral` (transparent border-only) and `primary` (primary-tinted). Full variant set: `destructive`, `warning`, `info`, `success`, `neutral`, `primary`.

### New Helpers

- **`FlowLive.ExecutionHelpers`** — shared `status_icon/1`, `short_id/1`, `format_duration/1`, `format_time/1` for flow execution views.

### CSS Tokens

- Approved UI font-size scale: `text-2xs`, `text-xs`, `text-sm`, `text-lg`, `text-2xl`, and `text-4xl` for public heroes only.
- Do not use responsive font-size variants (`md:text-*`), `text-micro`, `text-base`, `text-xl`, `text-3xl`, or arbitrary pixel sizes such as `text-[10px]`.
- `bg-editor-bg` — editor dark background color. Use instead of `bg-[#1e1e2e]`.

### New Components (US-003)

- **`BlackboexWeb.Components.SidebarTreeComponent`** (LiveComponent) — `sidebar_tree_component.ex`
  - **Type:** `live_component` — use `<.live_component module={SidebarTreeComponent} ...>`
  - **Assigns:** `:id` (required, string), `:current_scope` (map | nil), `:current_path` (string), `:collapsed` (boolean, accepted but ignored — sidebar hides us when collapsed)
  - **Internal state:**
    - `:projects` — list of `%{project: %Project{}, pages_count: int, apis_count: int, flows_count: int, playgrounds_count: int, approvals_count: int}` from `Projects.list_user_projects_with_counts/2`, loaded in `update/2`
    - `:expanded` — list of string keys (e.g. `"project:uuid"`, `"apis:uuid"`) merged from `Accounts.get_user_preference/3` at `["sidebar_tree", "expanded"]` and auto-expand from current path
    - `:tree_children` — map `%{"apis:<project_id>" => [%Api{}], ...}` populated lazily on expand
  - **ID key convention:** `"project:<uuid>"` (project row), `"pages:<uuid>"`, `"apis:<uuid>"`, `"flows:<uuid>"`, `"playgrounds:<uuid>"` (group rows, keyed by project_id)
  - **Internal state (US-201 additions):**
    - `:create_modal` — `nil` (closed) or `%{type: string, project_id: string, parent_id: string | nil}`. Type is always singular (`"api"`, `"flow"`, `"page"`, `"playground"`). Group-type strings (`"apis"`, etc.) are normalised on open.
    - `:create_error` — `string | nil` — inline error message set on failed create (changeset, limit, forbidden)
  - **Internal state (US-301 additions):**
    - `:open_menu_id` — `string | nil` — `"<singular_type>:<item_id>"` of the leaf whose ⋯ menu is open; only one at a time
    - `:renaming` — `nil` or `%{type: string, id: string, value: string}` — which leaf is in inline-rename mode and its current value
    - `:rename_error` — `string | nil` — error message from a failed rename (blank name or changeset error)
    - `:delete_modal` — `nil` or `%{type: string, id: string, name: string, confirm_text: string}` — state of the destructive-delete confirmation modal
  - **Internal state (US-401 additions):**
    - `:move_error` — `string | nil` — human-readable error message set when a DnD move is rejected; cleared on the next successful move
  - **DnD markup (US-401):**
    - The `<nav>` root carries `phx-hook="TreeDnD"` and `phx-target={@myself}` so that the `TreeDnD` JS hook delivers `move_node` events directly to this LiveComponent
    - Each group `<ul>` (when expanded) carries `data-tree-list data-parent-type={group_type} data-parent-id={project.id}` — used by Sortable.js to identify the drop zone and its type/parent
    - Each leaf `<li>` carries `data-tree-item data-node-id={item.id} data-node-type={singular_type}` — used by Sortable.js as the draggable unit
  - **Events handled:**
    - `"expand_node"` — `%{"type" => type, "id" => id}` — adds key to `:expanded`, lazy-loads children into `:tree_children`, persists async
    - `"collapse_node"` — `%{"type" => type, "id" => id}` — removes key from `:expanded`, persists async
    - `"open_create_modal"` — `%{"type" => type, "project-id" => pid}` (+ optional `"parent-id"`) — normalises type to singular, sets `:create_modal` assign
    - `"close_create_modal"` — clears `:create_modal` assign
    - `"create_resource"` — `%{"type" => type, "project_id" => pid, "name" => name}` (+ optional `"parent_id"`) — authorises via `@create_actions` whitelist, calls domain context, then `push_navigate` to canonical URL
    - `"open_item_menu"` — `%{"type" => singular_type, "id" => id}` — toggles `:open_menu_id`; closes if same item clicked again
    - `"close_item_menu"` — clears `:open_menu_id`
    - `"start_rename"` — `%{"type" => singular_type, "id" => id}` — sets `:renaming` from tree_children cache, closes menu
    - `"cancel_rename"` — clears `:renaming` and `:rename_error`
    - `"submit_rename"` — `%{"type" => type, "_id" => id, "value" => name}` — trims name, authorises via `@update_actions` whitelist, calls `fetch_owned_item` (IDOR check), calls `do_update`, then `refresh_children`; blank name sets `:rename_error`
    - `"open_delete_modal"` — `%{"type" => singular_type, "id" => id}` — sets `:delete_modal` from tree_children cache, closes menu
    - `"update_delete_confirm"` — `%{"confirm" => text}` — updates `:delete_modal.confirm_text` for live matching
    - `"close_delete_modal"` — clears `:delete_modal`
    - `"confirm_delete"` — authorises via `@delete_actions` whitelist, calls `fetch_owned_item` (IDOR check), calls `do_delete`, then `refresh_children`; if current path contains deleted item's id/slug, `push_navigate` to org overview
    - `"move_node"` — `%{"node_id" => id, "node_type" => type, "new_parent_type" => pt, "new_parent_id" => pid, "new_index" => idx}` — pushed by `TreeDnD` JS hook on drag-end; validated against `@valid_move_combos` compile-time whitelist, then authorised (IDOR + policy), then applies domain move; on success refreshes source + destination groups; on failure sets `:move_error` and answers `%{moved: false}`, and the item goes back
  - **Movement rules (US-401):**
    | From | To | Allowed? |
    |---|---|---|
    | page → other parent page (same project) | same project | YES — `Pages.move_page/3` |
    | page → other project | — | NO — `:forbidden` |
    | api / flow / playground → other project (same org) | same org | YES — `Apis.move_api/2`, `Flows.move_flow/2`, `Playgrounds.move_playground/2`. Not a flow or an API that works together with others of its project |
    | any → other org | — | NO — `:forbidden` |
    | cross-type (api → flows group, etc.) | — | NO — `:invalid_target_type` |
  - **Security:** `@create_actions`, `@update_actions`, `@delete_actions` are compile-time whitelists mapping type strings to LetMe action atoms — no `String.to_atom/1` on user input. `fetch_owned_item/3` verifies resource belongs to `scope.organization.id` before any mutation (IDOR defense in depth). Confirm-to-delete pattern prevents accidental destructive actions. `@valid_move_combos` is a compile-time list of `{node_type, parent_type}` tuples; any unrecognised combination is rejected before hitting the DB.
  - **Auto-expand:** parses `:current_path` for `/orgs/:slug/projects/:slug[/type]` pattern; auto-expands matching project + group without a round-trip
  - **Canonical URL patterns:**
    - APIs: `/orgs/:org_slug/projects/:project_slug/apis/:api_slug/edit`
    - Flows: `/orgs/:org_slug/projects/:project_slug/flows/:flow_id/edit`
    - Pages: `/orgs/:org_slug/projects/:project_slug/pages/:page_slug/edit`
    - Playgrounds: `/orgs/:org_slug/projects/:project_slug/playgrounds/:playground_slug/edit`
  - **Children loading:** uses `Apis.list_for_project/1`, `Flows.list_for_project/1`, `Pages.list_page_tree/1`, `Playgrounds.list_for_project/1`; Pages render recursively inside this single sidebar tree.
  - **Persistence:** expanded state written asynchronously via `Task.Supervisor.start_child(Blackboex.TaskSupervisor, ...)`
  - **Wired in:** `app_sidebar.ex` — the WORK group always renders this component (the app sidebar is always fully expanded; there is no collapse mode). The component `id` is derived as `"#{sidebar_id}-tree"` to avoid duplicate-ID errors.
  - **Project-scoped actions:** when a project is expanded, the subtree includes a "Settings" link plus the artifact groups. There is no project-level Agent entry.
  - **Project creation entry point:** below the project list (or below the "No projects yet." empty-state message) the tree renders a `New project` link to `/orgs/:org_slug/projects/new` with `data-testid="sidebar-new-project"`. The link is computed by `new_project_url/1` and is the canonical UI surface for project creation — there is intentionally no separate "+ Project" button in the sidebar header or org switcher dropdown.
