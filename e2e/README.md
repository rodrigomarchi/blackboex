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
