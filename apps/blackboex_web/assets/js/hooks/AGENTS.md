# JavaScript LiveView Hooks

## Overview

Phoenix LiveView hooks are JavaScript objects that manage client-side behaviour for DOM elements tagged with `phx-hook="HookName"`. Each hook can listen for LiveView server pushes (`handleEvent`), send events back to the server (`pushEvent`), and react to DOM lifecycle callbacks (`mounted`, `updated`, `destroyed`).

Hooks in this project are split by responsibility:

- `assets/js/hooks/**` — LiveView hook wiring only: DOM lookup, listener registration, `pushEvent`, `handleEvent`, lifecycle cleanup.
- `assets/js/hooks/global/**` — global hooks loaded by `app.js`.
- `assets/js/lib/**` — calculations, parsing, payload builders, editor setup, browser adapters, storage, layout, and render helpers.
- `assets/test/hooks/**` — hook tests, mirrored by hook area.
- `assets/js/lib/ui/ask.js` — the only way the JavaScript asks something: `askYesNo` and `askText` open a dialog of ours. Never use `window.confirm`, `window.prompt` or `window.alert`. What the server asks uses `ui/confirm_dialog.ex`.
- `assets/test/lib/**` — library tests, mirrored by library area.

`app.js` is the single LiveSocket owner for the main web layout. It imports every public hook used by that layout and builds a complete `hooks` map before calling `new LiveSocket(...)`.

**Mandatory:** every new or changed hook needs a test under `assets/test/hooks/**`; every new or changed lib needs a test under `assets/test/lib/**`. Vendor files are not part of the refactoring/test scope.

---

## Hook Catalog

### `CodeEditor` (`hooks/code_editor.js`)

**Purpose:** Mounts a read-only or editable [CodeMirror 6](https://codemirror.net/) code editor inside a div. Supports multiple languages and optional blur-triggered event pushing.

**Registered in:** `assets/js/app.js`

**Logic libs:** `lib/editor/code_editor.js`, `lib/codemirror_setup.js`, `lib/codemirror_theme.js`

**Tests:** `test/lib/editor/code_editor.test.js`, `test/lib/codemirror_setup.test.js`

**Used by:** `components/shared/code_editor_field.ex` via `phx-hook="CodeEditor"`

**DOM attributes:**

- `data-language` — language identifier for syntax highlighting (default: `"text"`; common values: `"json"`, `"elixir"`)
- `data-readonly` — `"true"` makes the editor non-editable
- `data-minimal` — `"true"` applies a stripped-down UI (no line numbers, no gutter)
- `data-value` — initial document content; also drives `updated()` diffs
- `data-event` — LiveView event name to push on blur (optional)
- `data-field` — field name included in the push payload alongside `value` (optional)

**Pushes to LiveView:**

- `<data-event value>` — fires on editor blur when `data-event` is set; payload is `%{value: string}` or `%{field: string, value: string}` when `data-field` is also set

**Handles from LiveView:** none

**Lifecycle:** `mounted` (initialises CodeMirror), `updated` (syncs `data-value` if it changed), `destroyed` (destroys the editor view)

---

### `PlaygroundEditor` (`hooks/playground_editor.js`)

**Purpose:** Full-featured Elixir code editor for the Playground page. Extends CodeMirror with keyboard shortcuts, 300 ms debounced live sync, and server-driven autocomplete.

**Registered in:** `assets/js/app.js`

**Logic libs:** `lib/editor/playground_editor.js`, `lib/elixir_completion.js`

**Tests:** `test/lib/editor/playground_editor.test.js`, `test/lib/elixir_completion.test.js`

**Used by:** `components/shared/playground_editor_field.ex` via `phx-hook="PlaygroundEditor"`

**DOM attributes:**

- `data-value` — initial document content; also drives `updated()` diffs

**Pushes to LiveView:**

- `"run"` — triggered by `Cmd+Enter` / `Ctrl+Enter`; payload `%{}`
- `"save_code"` — triggered by `Cmd+S` / `Ctrl+S`; payload `%{}`
- `"format_code"` — triggered by `Cmd+Shift+F` / `Ctrl+Shift+F`; payload `%{}`
- `"update_code"` — debounced (300 ms) on every document change; payload `%{value: string}`
- `"get_completions"` — sent by the Elixir completion source (see `lib/elixir_completion.js`) when the user types; payload includes cursor context

**Handles from LiveView:**

- `"formatted_code"` — replaces the full document with `%{code: string}` (response to a format request)
- `"completion_results"` — resolves pending completion promise with `%{items: [...]}` (server-driven autocomplete)
- `"playground_editor:set_value"` — replaces the full document with `%{code: string}`; sent by the AI agent after a chat run completes

**Lifecycle:** `mounted` (initialises CodeMirror with keymap, update listener, and completion extension), `updated` (syncs `data-value` if it changed), `destroyed` (destroys the editor view)

---

### `DrawflowEditor` (`hooks/drawflow_editor.js`)

**Purpose:** Manages the visual flow canvas (Drawflow library) for the API flow editor. Handles the steps of the sidebar (dragged, or chosen with a click, a tap or the keyboard), auto-layout via dagre, zoom/pan toolbar actions, and execution-view overlays with per-node status pills and embedded CodeMirror JSON viewers.

**Registered in:** `assets/js/app.js`

**Logic libs:** `lib/flow/drawflow_converter.js`, `lib/flow/node_catalog.js`, `lib/flow/drawflow_layout.js`, `lib/flow/execution_view.js`

**Tests:** `test/lib/flow/**`, `test/hooks/drawflow_editor.test.js`

**Used by:** `live/flow_live/edit.ex` via `phx-hook="DrawflowEditor"`

**DOM attributes:**

- `data-definition` — JSON string of the flow in **BlackboexFlow** canonical format (`{version, nodes, edges}`)

**Pushes to LiveView:**

- `"node_selected"` — when a node is clicked; payload `%{id: string, type: string, data: map}`
- `"node_deselected"` — when a node is unselected, removed, or empty canvas is clicked; payload `%{}`
- `"save_definition"` — response to `"export_definition"` server request; payload `%{definition: BlackboexFlowMap}`
- `"test_step"` — response to `"export_step_test"`; payload `%{definition: BlackboexFlowMap}`
- `"open_exec_node"` — when a step of the execution view is clicked; payload `%{"node-id": string}`
- `"canvas_opened"` — the hook is ready. Its code loads after the page, so it does not hear what the server pushed on mount, and the server says it again; payload `%{}`
- `"canvas_changed"` — there is something to save, or there is no more; payload `%{unsaved: boolean}`
- `"show_json_preview"` — response to `"export_json_preview"` server request; payload `%{definition: BlackboexFlowMap}`

**Handles from LiveView:**

- `"set_node_data"` — updates a node's internal data and re-renders its label; payload `%{id: string, data: map}`
- `"export_definition"` — triggers client to serialize the canvas and push `"save_definition"` back; payload `%{}`
- `"export_json_preview"` — triggers client to serialize and push `"show_json_preview"` back; payload `%{}`
- `"load_execution_view"` — replaces the canvas with an execution overlay showing status pills and JSON output per node; payload `%{definition: BlackboexFlowMap, nodes: [%{id, status, duration_ms}]}`
- `"export_step_test"` — serializes the canvas, saved or not, and pushes `"test_step"` back; payload `%{}`
- `"select_node"` — selects a node and brings it to the middle; payload `%{id: string}`
- `"unselect_node"` — its panel closed, so a click on the same node opens it again, and the canvas goes back to where it was before the panel (`visibleStep`); payload `%{}`
- `"highlight_changes"` — marks the steps that a proposal adds or changes, and shows the first one. An empty list removes the marks; payload `%{nodes: [%{id, change}]}`
- `"flow_chat:reload_definition"` — replaces the flow on the canvas and ends an execution view; payload `%{definition: BlackboexFlowMap}`
- `"clear_execution_view"` — restores the canvas to the pre-execution state; payload `%{}`
- `"definition_saved"` — there is nothing more to save; payload `%{}`
- `"editor_opened"` — the page is new for the server, also after a lost connection. Answers `"canvas_changed"` when there is something to save; payload `%{}`

**Selection:** the field that a person writes in loses the focus before the canvas says which step is selected. Without it, the text would go to the other step.

**New step:** it is selected at once, so its panel opens, but not on a phone, where the panel covers the steps. The server keeps one panel open at a time.

**View:** `openView` shows the whole flow, never smaller than 60%. The canvas shrinks around its middle, so move it only with the functions of `lib/flow/drawflow_layout.js`.

**Execution view:** nobody can change it, and the exports always give the flow, never the execution. It shows the node that failed. A node in focus stays in the middle while panels open, until the person moves the canvas.

**Lifecycle:** `mounted` (starts Drawflow, wires toolbar, drag-drop, and all event handlers), `destroyed` (clears the editor)

---

### `ResizablePanels` (`hooks/resizable_panels.js`)

**Purpose:** Enables drag-to-resize for playground panels. Finds all `[data-resize-handle]` elements inside the hook element, attaches mouse/touch drag handlers, enforces min/max constraints, and persists sizes to `localStorage` under the key `"playground-panel-sizes"`.

**Registered in:** `assets/js/app.js`

**Logic libs:** `lib/ui/resizable_panels.js`

**Tests:** `test/hooks/resizable_panels.test.js`, `test/lib/ui/resizable_panels.test.js`

**Used by:**

- `live/playground_live/edit.ex` via `phx-hook="ResizablePanels"` on `#playground-panels`
- `live/page_live/edit.ex` via `phx-hook="ResizablePanels"` on `#page-edit-root`

**DOM attributes on `[data-resize-handle]` children (not the hook element itself):**

- `data-resize-direction` — `"vertical"` (controls height) or `"horizontal"` (controls width)
- `data-resize-target` — `id` of the panel element to resize
- `data-resize-css-var` — _(optional)_ CSS custom property name (e.g. `"--playground-output-pane-height"`) to write the size to on `:root` instead of mutating `style.height/width` on the target. Use this when the target is inside a LiveView region whose re-render would otherwise reset the inline style; declare the target with `style="height: var(--name, <default>);"` so the server-rendered style is stable and the CSS variable carries the user's chosen size.

**Constraints (hardcoded):**

- vertical: min 100 px, max 600 px
- horizontal: min 200 px, max 500 px

**Pushes to LiveView:** none

**Handles from LiveView:** none

**Lifecycle:** `mounted` (restores persisted sizes, attaches drag handlers), `destroyed` (removes all listeners and cleans up overlay)

---

### `TiptapEditor` (`hooks/tiptap_editor.js`)

**Purpose:** Mounts a full rich-text editor (Tiptap + ProseMirror) with Markdown serialisation, slash commands, bubble menu, syntax-highlighted code blocks (lowlight), tables, task lists, links, images, and character count. Content is serialised as Markdown before being pushed to the server.

**Registered in:** `assets/js/app.js`

**Logic libs:** `lib/tiptap/lowlight_languages.js`, `lib/tiptap/bubble_menu.js`, `lib/tiptap/editor_options.js`, `lib/tiptap/markdown_sync.js`, `lib/tiptap/rich_markdown.js`, `lib/tiptap/slash_commands.js`, `lib/tiptap/code_block_lang.js`, `lib/ui/ask.js`

**Tests:** `test/lib/tiptap/**`

**Used by:** `components/shared/tiptap_editor_field.ex` via `phx-hook="TiptapEditor"`

**DOM attributes:**

- `data-value` — initial Markdown content; also drives `updated()` diffs
- `data-readonly` — `"true"` makes the editor non-editable
- `data-event` — LiveView event name to push on content change (optional)
- `data-field` — field name included in the push payload (optional)
- `data-placeholder` — placeholder text shown when the editor is empty (default: `"Type '/' for commands..."`)

**Pushes to LiveView:**

- `<data-event value>` — debounced (500 ms) on every content change and immediately on `Cmd+S`; payload is `%{value: markdown_string}` or `%{field: string, value: markdown_string}` when `data-field` is set

**Handles from LiveView:** none

**Lifecycle:** `mounted` (initialises Tiptap with all extensions and bubble menu), `updated` (syncs `data-value` when changed externally, skips update if it was triggered by the hook's own push to avoid infinite loops), `destroyed` (destroys the editor and clears the debounce timer)

---

### `KeyboardShortcuts` (`hooks/global/keyboard_shortcuts_hook.js`)

**Purpose:** Mod+S and Mod+Enter in the API editor, also with the cursor outside the code. It sends the event that the open tab names, and nothing in a tab without one.

**Used by:** `live/api_live/edit/editor_shell.ex`

**Logic libs:** `lib/global/keyboard_shortcuts.js`

**Tests:** `test/hooks/global/keyboard_shortcuts_hook.test.js`, `test/lib/global/keyboard_shortcuts.test.js`

**DOM attributes:** `data-save` (event of Mod+S, tab Code) and `data-send` (event of Mod+Enter, tab Run)

---

### `LocalTime` (`hooks/global/local_time_hook.js`)

**Purpose:** Writes the moment of a `<time datetime>` in the time zone of the browser. `data-show` is `moment`, `day` or `clock`.

**Used by:** `components/shared/local_time.ex`

**Logic libs:** `lib/browser/local_time.js`

**Tests:** `test/hooks/global/local_time_hook.test.js`

---

### `EmptyFiles` (`hooks/global/empty_files_hook.js`)

**Purpose:** LiveView drops a chosen file with nothing inside and tells nobody. This shows its element, with the names in `[data-names]`.

**Used by:** `components/shared/file_drop.ex`, for the input `data-upload`

**Tests:** `test/hooks/global/empty_files_hook.test.js`

---

### `UnsavedGuard` (`hooks/global/unsaved_guard_hook.js`)

**Purpose:** Asks before a person leaves a screen with changes that are not saved, by a link or by closing the tab. An editor that saves by itself does not use it: it sends what is missing with `beforeLeaving`.

**Used by:** `live/api_live/edit/chat_live.ex`, on `#api-code`. The flow editor calls `guardUnsaved` itself.

**Logic libs:** `lib/browser/leaving.js`, `lib/ui/ask.js`

**DOM attributes:** `data-unsaved`, `"true"` while there are changes. A `CodeEditor` inside also tells it about text that is on its way to the server

---

### `FlashTimeout` (`hooks/global/flash_timeout_hook.js`)

**Purpose:** Closes a notice 5 seconds after its last message, with the same click that a person gives. It waits while the pointer is over it. Errors do not use it.

**Registered in:** `assets/js/app.js`

**Tests:** `test/hooks/global/flash_timeout_hook.test.js`

**Used by:** `components/ui/flash.ex`

---

### `ChatComposer` (`hooks/global/chat_composer_hook.js`)

**Purpose:** The field of a public chat. Enter sends, also when there is only a file, and Shift+Enter breaks the line, the field grows with the text, and the text goes away only after the server accepts it. Keeps the id of the conversation in `sessionStorage`, so a reload or a reconnection goes on with it.

**Used by:** `components/interfaces/chat_view.ex`, on the form

**Events:** pushes `resume` with `id`; receives `chat:conversation` with `id` (`null` starts again)

**DOM attributes:** `data-key`, the token of the chat

**Tests:** `test/hooks/global/chat_composer_hook.test.js`

---

### `FormAnswer` (`hooks/global/form_answer_hook.js`)

**Purpose:** Keeps in `sessionStorage` the id of the answer that a person waits for in a public form, so a reload or a server that restarts does not show an empty form.

**Used by:** `live/public_live/form.ex`, on the `<main>` of a form that shows what the flow gives

**Events:** pushes `resume` with `id`; receives `form:answer` with `id` (`null` forgets it)

**DOM attributes:** `data-key`, the token of the form

**Tests:** `test/hooks/global/form_answer_hook.test.js`

---

### `FrameHeight` (`hooks/global/frame_height_hook.js`)

**Purpose:** Says to the site around a form how tall it is, each time it changes, so its frame has no scroll bar. `assets/js/embed.js` hears the message `{blackboexHeight}`.

**Used by:** `live/public_live/form.ex`, only in `/embed/f/:token`

**Tests:** `test/hooks/global/frame_height_hook.test.js`

---

### `ChatAutoScroll` (`hooks/global/chat_auto_scroll_hook.js`)

**Purpose:** Keeps a scrollable chat timeline pinned to the bottom as new messages and streaming tokens arrive. Uses both a `MutationObserver` and a 150 ms polling interval to catch morphdom text patches that the observer may miss. Pauses auto-scroll when the user manually scrolls up.

**Used by:**

- `components/editor/chat_panel.ex` on `#chat-messages` via `phx-hook="ChatAutoScroll"`
- `components/editor/chat/panel.ex` (the shared `<.agent_chat_panel>` shell) on every chat timeline (`#flow-chat-timeline`, `#page-chat-timeline`, `#playground-chat-timeline`, `#project-agent-chat-timeline`) via `phx-hook="ChatAutoScroll"`
- `components/interfaces/chat_view.ex` on the messages of a public chat

**Logic libs:** `lib/global/auto_scroll.js`

**Tests:** `test/hooks/global/auto_scroll_hooks.test.js`

**DOM attributes:** none

**Pushes to LiveView:** none

**Handles from LiveView:** none

**Lifecycle:** `mounted` (sets up MutationObserver, polling interval, and scroll listener), `updated` (scrolls to bottom if user has not scrolled up), `destroyed` (disconnects observer, clears interval)

---

### `EditorAutoScroll` (`hooks/global/editor_auto_scroll_hook.js`)

**Purpose:** Keeps the file editor's code region scrolled to the bottom during AI streaming. Polls every 150 ms for height changes and watches for manual scroll-up to pause auto-scroll. Targets the first `.overflow-y-auto` child inside the hook element.

**Used by:** `components/editor/file_editor.ex` on `#editor-scroll-region` via `phx-hook="EditorAutoScroll"`

**Logic libs:** `lib/global/auto_scroll.js`

**Tests:** `test/hooks/global/auto_scroll_hooks.test.js`

**DOM attributes:** none

**Pushes to LiveView:** none

**Handles from LiveView:** none

**Lifecycle:** `mounted` (attaches polling interval and scroll listener), `updated` (scrolls to bottom if user has not scrolled up), `destroyed` (clears polling interval)

---

### `TreeDnD` (`hooks/tree_dnd.js`)

**Purpose:** Drag to reorder and to nest the items of a tree, with one Sortable.js instance for each `[data-tree-list]` inside the hook root. An item only moves inside its own tree: the group of Sortable is the id of the root.

**Logic libs:** `lib/ui/tree_dnd.js`. **Tests:** `test/lib/ui/tree_dnd.test.js`, `test/hooks/tree_dnd.test.js`. **Vendor:** `assets/vendor/sortable.js`.

**Used by:** `<.page_tree>`.

**DOM attributes (consumed):**

- `data-tree-handle` on the root: the selector of the part that drags. Without it, the whole item does
- `[data-tree-list]` with `data-parent-type` and `data-parent-id` on each list
- `[data-tree-item]` with `data-node-id` and `data-node-type` on each item

**Pushes (to the LiveView or the component of the root):** `"move_node"` with `%{node_id, node_type, new_parent_type, new_parent_id, new_index}`, only when the place changed. The server answers `{:reply, %{moved: false}, socket}` to refuse, and the item goes back.

---

### `MarkdownDiagrams` (`hooks/markdown_diagrams.js`)

**Purpose:** Draws the `mermaid` blocks of a rendered Markdown document. A block that cannot be drawn stays as text.

**Registered in:** `assets/js/app.js`, loaded only when a page uses it

**Logic libs:** `lib/tiptap/code_block_lang.js` (`enqueueRender`, `fitSvg`)

**Tests:** `test/hooks/markdown_diagrams.test.js`

**Used by:** `<.document>` in `components/shared/markdown.ex`, with `phx-update="ignore"`

**Lifecycle:** `mounted`

---

## Adding a New Hook

1. **Create** `assets/js/hooks/my_hook.js` exporting a plain object with `mounted()` and any other lifecycle methods needed.
2. **Move logic** into `assets/js/lib/**` first when the hook needs calculations, parsing, storage, payload building, editor setup, or browser side effects.
3. **Register** the hook by importing it in `assets/js/app.js` and adding it to the initial `hooks` map passed to `LiveSocket`.
4. **Add tests**:
   - Hook wiring tests go in `assets/test/hooks/**`.
   - Lib tests go in `assets/test/lib/**`.
5. **Add `phx-hook="MyHook"`** to the target element in the relevant HEEx template or component. Include `phx-update="ignore"` if LiveView should not re-render the element's children (typical for editor hooks).
6. **Document it** here: hook name, file, purpose, DOM attributes, events pushed/handled, lifecycle callbacks, logic libs, tests, and which component uses it.
