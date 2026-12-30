# Blackboex Browser E2E Suite

This is the local Playwright suite for user-facing UI regressions. It is
modeled after the RetroHexChat E2E setup, but uses `e2e.browser*` make targets
so it does not collide with the existing Elixir flow E2E scripts.

## Quick Start

```bash
make e2e.browser.install      # first time only: npm deps + Chromium
make e2e.browser.db.setup     # first time only: create + migrate blackboex_e2e
make e2e.browser              # run headed with slow-mo
make e2e.browser.headless     # run headless
make e2e.browser.ui           # Playwright UI mode
```

The headed/headless/UI targets reset the dedicated `blackboex_e2e` database
before running. That keeps the first-run onboarding wizard reachable and avoids
polluting dev or test data.

Full headed/headless runs execute `@feature:onboarding` first, then run the
remaining features. This keeps the first-run setup scenario independent from
workspace-bootstrapped features.

Coverage planning and progress are tracked in
[`COVERAGE_CHECKLIST.md`](./COVERAGE_CHECKLIST.md). Update it before and after
adding a new browser E2E feature.

## Running By Feature

Feature runs use `@feature:<name>` tags in spec titles. Specs are grouped by
feature directory and keep one user-facing scenario per file. This lets a
feature grow across multiple spec files while keeping one stable command.

```bash
make e2e.browser.feature FEATURE=pages
make e2e.browser.feature FEATURE=playgrounds
make e2e.browser.feature FEATURE=flows
make e2e.browser.feature.headed FEATURE=playgrounds
make e2e.browser.feature.reset FEATURE=onboarding
```

Costly real-agent E2E specs are opt-in and never run without an explicit provider
key. Dedicated targets cover each real-agent feature:

```bash
E2E_ANTHROPIC_API_KEY=sk-ant-... make e2e.browser.agent-pages
E2E_ANTHROPIC_API_KEY=sk-ant-... make e2e.browser.agent-pages.headed
E2E_ANTHROPIC_API_KEY=sk-ant-... make e2e.browser.agent-playgrounds
E2E_ANTHROPIC_API_KEY=sk-ant-... make e2e.browser.agent-playgrounds.headed
E2E_ANTHROPIC_API_KEY=sk-ant-... make e2e.browser.agent-apis
E2E_ANTHROPIC_API_KEY=sk-ant-... make e2e.browser.agent-apis.headed
```

These targets reset `blackboex_e2e`, configure the key through the LLM
Integrations UI, make a real provider call, review the generated proposal in the
editor shell, accept it, and verify persistence after reload. The Playground
Agent target also executes the accepted code and verifies runtime output. The API
Agent target invokes the accepted generated endpoint through the editor Run tab
and verifies the JSON response.

The non-reset feature targets are intended for fast iteration on isolated specs
that bootstrap their own workspace. That bootstrap may only create the
setup-completed flag, user, organization, and default project. Feature data
such as pages, playgrounds, flows, env vars, integrations, invitations, and
projects must be created through the browser UI inside the spec. Use a reset
target for state-sensitive features such as onboarding.

Feature targets use the same Phoenix server port (`4003`), so run them
sequentially rather than in parallel.

From inside `e2e/`, the same runner is available through npm:

```bash
npm run test:feature -- --list
npm run test:feature -- pages
npm run test:feature:headed -- playgrounds
```

Every new browser E2E spec must live under `tests/<feature>/`, contain one
`test(...)`, and put its feature tag in the top-level `test.describe`, for
example:

```ts
test.describe('@feature:playgrounds Playgrounds history', () => {
  // tests...
});
```

Recommended layout:

```text
tests/
  onboarding/
    first-run.spec.ts
  guide/
    living-guide.spec.ts
  pages/
    open-first-page.spec.ts
    tiptap-block-matrix.spec.ts
  playgrounds/
    code-execution-persists.spec.ts
```

## Architecture

- Lives at the top level under `e2e/`, isolated from
  `apps/blackboex_web/assets/` where Vitest lives.
- Runs under `MIX_ENV=e2e` on `http://localhost:4003`.
- Uses a dedicated Postgres database, `blackboex_e2e`, configured in
  `config/e2e.exs` and expected on the same Docker Postgres port as tests
  (`5435` by default).
- Starts a real Phoenix server and real Chromium via Playwright.
- Uses black-box selectors: `data-testid` when available, then accessible
  labels/roles or stable IDs. No Tailwind class selectors.
