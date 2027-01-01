# Browser E2E Coverage Checklist

This file tracks browser E2E coverage for Blackboex by feature. The goal is to
expose product bugs and verify applied behavior, not only prove that screens
open.

## Scope Rules

- Real agent/chat features are covered only by explicit `@feature:agent-*`
  specs guarded by `E2E_RUN_REAL_AGENTS=1` and `E2E_ANTHROPIC_API_KEY`.
- Generated API workflows are covered only through costly real-agent specs. An API written by hand is
  covered by `@feature:apis`.
- Of the API keys, only the first one, which publishing creates, is covered.
- The E2E seed may only bootstrap setup/workspace state: setup-completed flag,
  user, organization, and default project. Pages, playgrounds, flows, env vars,
  integrations, invitations, and projects must be created through the browser UI.
- Every browser E2E must interact through the app, persist data, and verify the
  result through a user-visible surface or a real runtime execution.
- Keep one user-facing scenario per spec file, grouped under
  `tests/<feature>/`.
- Tag every feature with `@feature:<name>` so it can run independently:
  `make e2e.browser.feature FEATURE=<name>`.
- Feature runs share port `4003`; do not run multiple feature targets in
  parallel.

## Bug-Finding Standard

Good E2E assertions:

- Configure a Project Env Var, execute Playground or Flow code that reads it,
  then change/delete the var and prove the runtime result changes.
- Create data in Project A, switch to Project B, and prove the data is not
  leaked.
- Save a secret/integration key, reload, prove plaintext is not exposed, and
  prove configured/not-configured state changes on editor surfaces.
- Submit invalid input and prove the app blocks it with a visible error instead
  of silently saving or crashing.
- Delete/revoke something and prove the user can no longer use it.

Weak assertions to avoid:

- Page title is visible.
- Button exists.
- Modal opens.
- Form can be filled but no persisted/runtime/user-visible effect is checked.
- Success flash appears but no persisted or applied state is verified.

## Completed Coverage

- [x] `@feature:onboarding`
  - [x] First-run setup creates platform admin, organization, and initial
        project.

- [x] `@feature:pages`
  - [x] Opening `/pages` creates/loads the first page.
  - [x] Sidebar creates a root page and navigates to the editor.
  - [x] Title, markdown content, and status persist after reload.
  - [x] Slash command menu opens and inserts content.
  - [x] Bubble menu applies inline formatting, links, and alignment.
  - [x] Tiptap block matrix exercises supported block types.
  - [x] Mermaid block inserts, saves, and reloads.
  - [x] Page Agent editing is covered separately by `@feature:agent-pages`.

- [x] `@feature:agent-pages`
  - [x] Configure a real Anthropic key through the Integrations UI.
  - [x] Run the Page Agent against a real provider.
  - [x] Verify the proposal appears in the primary editor shell, not only chat.
  - [x] Accept the proposal and verify page content persists after reload.

- [x] `@feature:playgrounds`
  - [x] Opening `/playgrounds` creates/loads the first playground.
  - [x] Code execution persists output and history.
  - [x] Error execution persists and can be selected from history.
  - [x] Formatting/save persists after reload.
  - [x] Playground Agent editing is covered separately by
        `@feature:agent-playgrounds`.

- [x] `@feature:agent-playgrounds`
  - [x] Configure a real Anthropic key through the Integrations UI.
  - [x] Run the Playground Agent against a real provider.
  - [x] Verify the proposal appears in the primary editor shell, not only chat.
  - [x] Accept the proposal and verify code persists after reload.
  - [x] Execute the accepted code and verify real runtime output.

- [x] `@feature:agent-apis`
  - [x] Configure a real Anthropic key through the Integrations UI.
  - [x] Create a blank API through the browser UI.
  - [x] Run the API Agent against a real provider.
  - [x] Verify the proposal appears in the primary editor shell, not only chat.
  - [x] Accept the proposal and verify generated source persists after reload.
  - [x] Invoke the generated endpoint from the Run tab and verify JSON output.

- [x] `@feature:flows`
  - [x] The history filters by status, has pages, and the project chooses for how long to keep it.
  - [x] Create a blank flow from scratch.
  - [x] Drag nodes from palette and connect them on the canvas.
  - [x] Create a flow from a template.
  - [x] Palette exposes every supported editor node type.
  - [x] JSON preview shows the full definition.
  - [x] Edit and persist properties for all 14 supported node types.
  - [x] Run via editor UI and verify output plus execution timeline.
  - [x] Run via public webhook and verify execution history.
  - [x] Verify halted `webhook_wait` execution.
  - [x] Verify failed execution and surfaced error.
  - [x] Invalid run input stays in drawer and reports the error.
  - [x] Flow agent/chat editing is intentionally excluded.

- [x] `@feature:approvals`
  - [x] A flow waits, the sidebar counts it, and the count changes with the page open.
  - [x] Approve with a note and reject; the flows continue with the decision.

- [x] `@feature:forms`
  - [x] Create a form from a starting point, change its look with the preview, and publish it.
  - [x] Somebody without an account sees what is wrong, answers, and answers again on a phone.
  - [x] The answer appears with what the flow did, and the row is in the table.
  - [x] A form that stopped does not take answers.
- [x] `@feature:chats`
  - [x] Create a chat from a starting point; it says that AI is missing until there is a provider.
  - [x] Change how it starts with the preview, and publish it.
  - [x] Somebody without an account talks with it, and goes on after a reload, on a phone.
  - [x] The conversation appears with the steps of the flow, and the AI only reads the table.
  - [x] A chat that stopped does not take messages.
- [x] `@feature:guide`
  - [x] Every page opens in order, with its diagrams, and every link of the guide works.
  - [x] The examples have a request to approve, forms, chats, tables and a schedule.
  - [x] The Guide link of a screen opens the page that explains it.
- [x] `@feature:tables`
  - [x] Create a table from a starting point, with one more column and the preview.
  - [x] Add a row by hand, with its errors, and import and export a CSV file.
  - [x] Order, conditions, search and the row beside them.
  - [x] A flow writes a row through its webhook, and the row appears in the table.

- [x] `@feature:flow-repair`
  - [x] A failed run opens on the step that failed.
  - [x] Test one step with the data of that run, before and after an edit.
  - [x] Fix with AI (a local model): test, difference, marks on the canvas and approval.
  - [x] Run again from the failure, with the results that were saved.
  - [x] Compare versions and go back to one.

- [x] `@feature:projects`
  - [x] Project index loads for an authenticated user.
  - [x] Create a project from the UI.
  - [x] New project is visible in the sidebar.
  - [x] Project settings route loads for created/default projects.
  - [x] Home redirects to the last visited project.
  - [x] Project A pages, playgrounds, and flows are absent in Project B.

- [x] `@feature:env-vars`
  - [x] Empty state loads.
  - [x] Create, update, delete generic env vars through UI.
  - [x] Values are masked after save and never echoed in the list.
  - [x] Duplicate names show field validation and do not create a second row.
  - [x] Persistence survives reload.
  - [x] Tenant/project isolation holds.
  - [x] Playground runtime receives created, updated, and deleted env values.
  - [x] Flow runtime receives created, updated, and deleted env values.

- [x] `@feature:integrations`
  - [x] Integrations page loads without making an LLM call.
  - [x] Empty/not-configured state appears.
  - [x] Save, update, and remove Anthropic key.
  - [x] Key is masked and plaintext is not echoed.
  - [x] Reload keeps configured status.
  - [x] Page editor configured/not-configured banner changes without opening or
        calling agent/chat panels.

- [x] `@feature:spending`
  - [x] The price of the integration becomes the cost of each call.
  - [x] The pages warn close to the limit, and say when AI stopped.
  - [x] At the limit no call goes to the provider, and the run says why.
  - [x] A higher limit starts it again. A flow has its own limit.

- [x] `@feature:members`
  - [x] Members page loads.
  - [x] Invite a new user by email.
  - [x] Invitation link acceptance creates/logs in the invited user.
  - [x] Invited user can access the intended org/project page.
  - [x] Member appears in the members list.
  - [x] Removed member can no longer access the project route.

- [x] `@feature:auth`
  - [x] Invalid login shows an error and stays on login.
  - [x] Login succeeds with password.
  - [x] Logout clears authenticated access.
  - [x] Authenticated routes redirect anonymous users to login.
  - [x] User settings page loads.
  - [x] Password update succeeds.
  - [x] Old password is rejected after update.
  - [x] New password logs in successfully.

- [x] `@feature:org-settings`
  - [x] Organization settings general route loads.
  - [x] Organization display name persists after reload.
  - [x] Organization slug/route remains stable after rename.
  - [x] Project display name persists after reload.
  - [x] Project slug/route remains stable after rename.
  - [x] Updated names appear in navigation/settings surfaces.

- [x] `@feature:navigation`
  - [x] Sidebar creates pages, playgrounds, and flows.
  - [x] Created artifacts are reachable from sidebar navigation after reload.
  - [x] Project-level Agent navigation is absent because the project agent was
        removed.
  - [x] Browser back/forward retains expected editor state.
  - [x] Project settings tabs navigate to Env Vars, LLM Integrations, and
        Members.

- [x] `@feature:guards`
  - [x] `/setup` returns 404 after first-run setup is completed.
  - [x] Public routes do not redirect anonymous users to login.
  - [x] Authenticated-only routes redirect anonymous users.
  - [x] Project-scoped routes reject wrong org/project combinations.
  - [x] Missing flow records show safe not-found behavior and return to the
        scoped flows index.

- [x] `@feature:phone`
  - [x] The code and the Run tab of an API, the panel of a table and the panel of
        a step fit the screen, and nothing is over them.

## Out Of Scope Until Explicitly Re-enabled

- [ ] API publishing, API analytics, and full API edit iteration after initial generation.
- [ ] API key lifecycle and request validation.
- [ ] Agent/chat panels for Flows. Project-level agent was removed.
