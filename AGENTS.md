# AGENTS.md — Blackboex

## What Is This

Blackboex is a platform where users describe APIs in natural language and an AI agent generates, compiles, tests, and publishes them as live HTTP endpoints. Built as an Elixir umbrella app with strict domain/web separation.

## Stack

- Elixir 1.20+ / OTP 29+ / Phoenix 1.8+ / LiveView 1.2+ / Ecto 3.x
- PostgreSQL 16+ / Oban (async jobs) / PubSub (real-time)
- Tailwind CSS + esbuild (no npm for build) / shadcn-style components
- ReqLLM for LLM calls, on our own agent runtime (`Blackboex.Agents`)

## Project Structure

```
apps/blackboex/       — Domain app (zero Phoenix deps). Business logic, schemas, workers.
apps/blackboex_web/   — Web app. Phoenix, LiveView, dynamic API routing.
config/               — Shared + per-env configuration
docs/                 — Architecture, gotchas, agent evaluation, onboarding smoke test
e2e/                  — Browser E2E tests (Playwright)
infra/                — Local observability stack config (Prometheus, Grafana, Loki, Tempo)
scripts/              — CI and deploy scripts
```

## Structural Patterns — Mandatory

### Context Decomposition
- Every context with data has: **facade** (`defdelegate`) + **\*Queries module** + sub-contexts if >300 lines
- Facade is the public API. External callers (web, workers) **NEVER** import sub-modules directly
- `*Queries` modules contain ONLY query builders (`import Ecto.Query`). No side effects, no `Repo` calls inside queries
- Sub-contexts contain business logic. They call `*Queries` for data access
- Schemas stay in their own files with changesets. Schemas NEVER move paths

### When to Decompose
- Context facade > 300 lines → extract sub-contexts with `defdelegate`
- 3+ inline `Ecto.Query` calls → extract to `*Queries` module
- GenServer > 200 lines → extract logic into sub-modules, keep GenServer as thin shell
- Pipeline/workflow > 400 lines → split by phase/responsibility

### Naming Conventions
- Context facade: `Blackboex.Apis` (singular namespace, plural for collections)
- Sub-context: `Blackboex.Apis.Files`, `Blackboex.Apis.Versions`
- Query module: `Blackboex.Apis.FileQueries`, `Blackboex.Apis.VersionQueries`
- Schema: `Blackboex.Apis.Api`, `Blackboex.Apis.ApiFile` (singular)
- Worker: stays at current path, never rename (Oban jobs reference module name)

### Security
- `Blackboex.LLM.SecurityConfig` is the SINGLE source for allowed/prohibited modules
- Never duplicate these lists. Always reference `SecurityConfig`
- Exception: `Blackboex.Playgrounds.Executor.allowed_modules/0` is an explicitly
  documented playground-specific allowlist because playground scripts allow
  interactive `IO` and helper modules that generated API handlers cannot use.

## Sub-AGENTS.md Index

- `apps/blackboex/AGENTS.md` — Domain contexts, public APIs, invariants
- `apps/blackboex/lib/blackboex/accounts/AGENTS.md` — Auth, Scope, UserToken, UserQueries
- `apps/blackboex/lib/blackboex/apis/AGENTS.md` — Core API entity, files, versions, lifecycle, Registry
- `apps/blackboex/lib/blackboex/artifact_proposals/AGENTS.md` — Unified draft→review→accept proposals for api/flow/page/playground outputs
- `apps/blackboex/lib/blackboex/flows/AGENTS.md` — Visual workflow flows, Drawflow editor, CRUD, versions
- `apps/blackboex/lib/blackboex/agent/AGENTS.md` — API agent facade and its code pipeline
- `apps/blackboex/lib/blackboex/agents/AGENTS.md` — Unified agent runtime (Engine/Session/ChainRunner/adapters) + optional planning mode (PlanGenerator)
- `apps/blackboex/lib/blackboex/plans/AGENTS.md` — Artifact plans (Plan/PlanTask), draft→approve→execute for api/flow/page/playground
- `apps/blackboex/lib/blackboex/code_gen/AGENTS.md` — Compiler, sandbox, DiffEngine
- `apps/blackboex/lib/blackboex/agent_conversations/AGENTS.md` — Conversations, runs and events for every agent
- `apps/blackboex/lib/blackboex/docs/AGENTS.md` — Docs facade, DocGenerator, OpenAPI
- `apps/blackboex/lib/blackboex/llm/AGENTS.md` — LLM facade, SecurityConfig, CircuitBreaker
- `apps/blackboex/lib/blackboex/organizations/AGENTS.md` — Multi-tenancy, OrganizationQueries
- `apps/blackboex/lib/blackboex/policy/AGENTS.md` — LetMe authorization
- `apps/blackboex/lib/blackboex/telemetry/AGENTS.md` — OpenTelemetry, events
- `apps/blackboex/lib/blackboex/pages/AGENTS.md` — Pages context, Markdown content
- `apps/blackboex/lib/blackboex/playgrounds/AGENTS.md` — Playgrounds context, Executor sandbox, `record_ai_edit/3`
- `apps/blackboex/lib/blackboex/playground_agent/AGENTS.md` — AI chat agent for Playgrounds (facade, CodePipeline, Prompts)
- `apps/blackboex/lib/blackboex/page_agent/AGENTS.md` — AI chat agent for Pages (facade, ContentPipeline, Prompts)
- `apps/blackboex/lib/blackboex/flow_agent/AGENTS.md` — AI chat agent for Flows (facade, DefinitionPipeline, Prompts)
- `apps/blackboex/lib/blackboex/flow_executor/AGENTS.md` — Parses, validates and runs flow definitions, and continues the ones that stopped
- `apps/blackboex/lib/blackboex/eval/AGENTS.md` — Deterministic regression checks for the agent harness (`mix blackboex.eval`)
- `apps/blackboex/lib/blackboex/approvals/AGENTS.md` — Decisions of people that flows wait for
- `apps/blackboex/lib/blackboex/flow_schedules/AGENTS.md` — Flows that run by themselves: cadence, cron, time zones, missed runs
- `apps/blackboex/lib/blackboex/two_steps/AGENTS.md` — The second step of the login: app of codes, recovery codes, required by an organization
- `apps/blackboex/lib/blackboex/quality/AGENTS.md` — Tests of what a flow answers: cases, checks, runs, what changed
- `apps/blackboex/lib/blackboex/usage/AGENTS.md` — How much the flows and the APIs of some projects work
- `apps/blackboex/lib/blackboex/history/AGENTS.md` — For how long a project keeps what happened, and what is never deleted
- `apps/blackboex/lib/blackboex/tables/AGENTS.md` — Data of a project: columns, rows, filters, CSV
- `apps/blackboex/lib/blackboex/files/AGENTS.md` — Files of a project: references, limits, who can open them, what is deleted
- `apps/blackboex/lib/blackboex/knowledge/AGENTS.md` — Documents that flows and AI search: reading, search by words and by meaning, sources
- `apps/blackboex/lib/blackboex/interfaces/AGENTS.md` — Pages where people start a flow: forms and chats
- `apps/blackboex/lib/blackboex/flow_executions/AGENTS.md` — FlowExecution + NodeExecution schemas, status state machine, execution lifecycle API
- `apps/blackboex/lib/blackboex/project_env_vars/AGENTS.md` — Project-scoped env vars and LLM integration keys (replaces FlowSecrets)
- `apps/blackboex/lib/blackboex/projects/AGENTS.md` — Project grouping within orgs, ProjectMembership roles, access rules
- `apps/blackboex/lib/blackboex/samples/AGENTS.md` — The Examples project: the guide of the product, and a working example of each feature
- `Blackboex.Samples.Manifest` — single source of truth for platform samples/templates used by APIs, Flows, initial workspaces, seeds, and sync tasks
- `apps/blackboex/lib/blackboex/workers/AGENTS.md` — Oban background workers (FlowExecutionWorker, HistoryWorker), queue names, enqueue patterns
- `apps/blackboex/lib/blackboex/testing/AGENTS.md` — TestRunner, TestingQueries
- `apps/blackboex/lib/blackboex/audit/AGENTS.md` — Who did what in an organization: what is recorded, and how
- `apps/blackboex_web/AGENTS.md` — Web layer, routing, auth flow
- `apps/blackboex_web/assets/AGENTS.md` — JavaScript assets, hooks/lib split, Vitest contracts
- `apps/blackboex_web/assets/js/hooks/AGENTS.md` — JavaScript LiveView hook catalog
- `apps/blackboex_web/lib/blackboex_web/components/AGENTS.md` — **FULL component catalog** (read before ANY UI work)
- `apps/blackboex_web/lib/blackboex_web/components/flow_editor/AGENTS.md` — Flow editor components
- `apps/blackboex_web/lib/blackboex_web/live/AGENTS.md` — LiveView patterns + catalog
- `apps/blackboex_web/lib/blackboex_web/hooks/AGENTS.md` — LiveView `on_mount` hooks and `live_session` composition
- `apps/blackboex_web/lib/blackboex_web/plugs/AGENTS.md` — Custom plugs
- `apps/blackboex_web/lib/blackboex_web/controllers/AGENTS.md` — HTTP controllers

## Essential Commands

```bash
make setup        # First-time: docker + deps + db
make server       # Dev server at localhost:4010
make ci           # Default validation: compile + JS checks + format + credo + duplication + security + tests + dialyzer
make test         # Full test suite
make lint         # format + credo --strict + duplication + security + dialyzer + JS + inline styles + bundle size
make precommit    # compile + format + test
make test.domain  # Domain app only
make test.web     # Web app only
make test.js      # JavaScript tests (Vitest/jsdom)
make lint.js      # JavaScript ESLint + format check
make e2e.browser.headless  # Browser E2E (Playwright) on MIX_ENV=e2e
make e2e                   # The flows of the templates over HTTP, with its own server and no network
```

## Critical Rules

1. **Domain app has ZERO Phoenix dependencies** — never import Phoenix modules there
2. **Every public function MUST have `@spec`**
3. **Credo strict mode + Dialyzer** — both must pass before any merge
4. **LiveViews MUST be thin** — delegate all logic to domain contexts
5. **All async work uses Task.async** — never `send(self(), :blocking_work)` in LiveView
6. **Mox for external services** — `ClientMock` (LLM)
7. **Oban for background jobs** — never spawn unsupervised processes for business logic
8. **TDD mandatory** — write tests FIRST, see them fail, then implement. No exceptions.
9. **JavaScript hooks/libs MUST be tested** — hooks in `assets/test/hooks/**`, libs in `assets/test/lib/**`
10. **Always run `make ci` after changes** — it runs the standard validation pipeline with parallel stages; also run targeted `make e2e.browser*` commands when browser E2E coverage is relevant
11. **Keep AGENTS.md in sync** — update when adding/changing modules, functions, components, or patterns
12. **A feature is ready when the guide explains it** — each one needs a page of the guide and an example that works in the Examples project (`samples/AGENTS.md`)

## Dependency Cycles

`make lint.cycles` fails on a cycle that has a compile-time dependency: a change of one file would
recompile all of them. Do not list modules in a module attribute when a function does the same.

`mix xref graph --format cycles`, in each app, shows the runtime cycles too. Those between schemas
(`belongs_to` and `has_many`) and a flow that runs another flow are fine. A sub-module that calls
its own facade is not: call the sibling module.

## One Home for Each Helper

`make lint.dup` fails on duplicated code. Use these before writing a helper again. If two
pieces of code only look alike, change one so that it says what it does. Do not add an
abstraction only to silence the tool.

| Need | Use |
|------|-----|
| Slug of a schema | `Blackboex.Slug.put/3` |
| A call to an address that a person wrote | `Blackboex.Network.guard/1` on the `Req` request, or `check/1`. Never call it without it |
| A time in words for a person, such as `5 seconds` | `Blackboex.Duration.words/1` |
| Pattern of an `ilike` search | `Blackboex.SearchPattern.contains/1` |
| API that a path calls | `Apis.get_callable_api_by_path/1`, `Apis.get_public_api_by_path/1` |
| Proposal of an agent run | `ArtifactProposals.propose_for_run/3` |
| Error of a call to a model that a person can read | `LLM.error_message/1` |
| Block of code or text in the answer of a model | `LLM.Block` |
| Content in a prompt that the model must give back | `PromptSanitizer.check_size/1` and `block/3`. `sanitize/2` cuts, so only for what it reads |
| Whether a flow can run | `FlowExecutor.Check.run/1` |
| Text of the files of an API as one module | `CodeGen.SourceFiles.build/2` |
| Plan review in the editors | `BlackboexWeb.Hooks.PlanReview` |
| New chat and cancel in the editors | `BlackboexWeb.Helpers.AgentChat` |
| How much flows or APIs worked in a time | `Blackboex.Usage` |
| Name, icon, color and address of an area | `BlackboexWeb.Areas` |
| Parse, compile or run user code | `Blackboex.CodeGen.UserCode`, after `AstValidator` |
| User message, LLM call or streamed block of an agent | `Agents.UserPrompt`, `Agents.SingleCall`, `Agents.FenceStream` |
| Type and foreign key of what an agent works on | `Agents.Subject` |
| Run a flow, new or stopped, and save its result | `FlowExecutor.execute/1` |
| Run a flow again, or test one node or a fix | `FlowExecutor.run_again/2`, `test_node/3`, `test_fix/2` |
| Difference between two flows | `Flows.changes/2` with `<.flow_changes>` |
| Nodes and edges of a sample flow | `Samples.FlowTemplates.Builder` |
| Confirmation dialog | `BlackboexWeb.Hooks.ConfirmDialog` with `<.confirm_dialog>` |
| Review, cancel and end of an agent run in an editor | `BlackboexWeb.Helpers.AgentChat` |
| Markdown as HTML | `<.markdown>` (`Components.Shared.Markdown`) |
| Errors of a changeset in one line | `Components.Helpers.format_changeset_errors/1` |

## Inter-Context Dependencies

```
Agent, FlowAgent, PageAgent, PlaygroundAgent ──→ Agents (shared runtime)
Agents ──→ AgentConversations, Plans, ArtifactProposals, LLM, CodeGen, Testing, Docs
ArtifactProposals ──→ Apis, Flows, Pages, Playgrounds, CodeGen
CodeGen ──→ LLM (SecurityConfig)
LLM, FlowExecutor ──→ ProjectEnvVars
Accounts ──→ Organizations ──→ Projects, Samples
```

## First-run Onboarding

A first-run setup form at `/setup` (`apps/blackboex_web/lib/blackboex_web/live/setup_live.ex`) bootstraps the platform admin user, organization, and project on a fresh database. Until completed, the `BlackboexWeb.Plugs.RequireSetup` plug redirects browser traffic to `/setup`. Public registration (`/users/register`) has been removed; new users join via invitation links (`/invitations/:token`).

## Key Data Flows

**1. Agent Run:** Scoped user message → `Agent.start_edit/3` (or `FlowAgent`/`PageAgent`/`PlaygroundAgent` `.start/3`) → `Agents.Engine` → Oban `Agents.KickoffWorker` → `Agents.Session` → family pipeline → `AgentConversations` events + PubSub → LiveView update

**1b. Artifact Review:** Completed api/flow/page/playground agent output → `ArtifactProposals.create_proposal/2` → LiveView shows the draft in the primary editor/canvas shell → user edits the draft payload in place → `accept_proposal/3` applies to the owning context or `reject_proposal/3` leaves persisted artifact state unchanged

**2. API Invocation:** HTTP `/api/:org/:project/:api/*` → `DynamicApiRouter` → rate limit per IP and API → `ApiAuth` → rate limit per key → `CodeGen.Sandbox` → JSON response

Full diagrams: `docs/architecture.md`.
## Test Patterns

### Fixture-First Policy (mandatory)

**Never create entities inline** with `%Schema{} |> changeset |> Repo.insert`. Always use fixture functions. All fixtures are auto-imported via `DataCase` (domain) and `ConnCase` (web) — no manual imports needed.

```
test/support/
├── data_case.ex                          — Auto-imports all fixtures + Mox.verify_on_exit!
├── mock_defaults.ex                      — stub_llm_client/1 (named setups)
├── mocks.ex                              — Mox.defmock definitions
└── fixtures/                             — One `*_fixtures.ex` per context; full list of functions
                                             and named setups in CLAUDE.md § Fixture-First Policy
```

### Composable Named Setups

```elixir
# Web tests: compose login + data setup in one line
setup [:register_and_log_in_user, :create_org_and_api]

# Domain tests: user + org
setup :create_user_and_org
```

### What NOT to do in tests

- No `import Blackboex.AccountsFixtures` — already auto-imported
- No `import Phoenix.LiveViewTest` — already auto-imported via ConnCase
- No `import Mox` + `setup :verify_on_exit!` — already automatic in DataCase
- No `defp create_org`, `defp build_api`, `defp insert_log` — use shared fixtures
- No `%Schema{} |> changeset |> Repo.insert` — use `*_fixture()` functions

### Mocks

- Mox — `ClientMock` (LLM)
- `Mox.verify_on_exit!` is automatic in DataCase — no manual setup needed
- Only add `import Mox` if tests use `expect/3` or `stub/3` directly
- Use `setup :stub_llm_client` for default LLM stubs

### Other

- **Sandbox:** `Blackboex.DataCase` for Ecto SQL sandbox
- **Test DB reset:** `mix test` / `make test` drops, recreates, and migrates `blackboex_test` before running tests. Keep this behavior so PostgreSQL bloat from rolled-back sandbox inserts does not accumulate across runs.
- **Index coverage:** `Blackboex.Repo.IndexCoverageTest` verifies every foreign key has a leading supporting index. Add indexes with new foreign keys.
- **Slow E2E:** expensive matrix-style E2E tests use `@moduletag :slow` and are excluded from default `mix test`. Run them with `mix test --include slow` or `make test.all`.
- **Browser E2E:** Playwright specs live in top-level `e2e/`, run under `MIX_ENV=e2e` on port 4003 against `blackboex_e2e`. Use `make e2e.browser.install` once, then `make e2e.browser.headless` for regression runs. The existing `make e2e` target remains the Elixir flow E2E script.
- **Oban:** Manual mode — use `Oban.Testing.assert_enqueued/2`
- **Tags:** `@moduletag :unit`, `:integration`, `:liveview`, `@tag :capture_log`
- **New schema = new fixture:** when adding a schema that will be inserted in tests, create the fixture BEFORE writing tests
