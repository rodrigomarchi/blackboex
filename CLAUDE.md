# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

NEVER commit unless the user explicitly asks for it. Always wait for an instruction like "make the commit" or similar before running git commit.

## Active Technologies

- Elixir ~> 1.20 / OTP 29+ + Phoenix 1.8+, Phoenix LiveView ~> 1.2, Ecto 3.x
- PostgreSQL 16+ via Ecto
- Tailwind CSS + esbuild for asset bundling (JS packages come from `apps/blackboex_web/assets/package.json`)
- shadcn-style component library (`components/ui/`)
- Bandit HTTP server

## Commands

```bash
make setup                     # First-time setup (docker + deps + db)
make server                    # Dev server (localhost:4010)
make test                      # Full test suite
make lint                      # All static analysis (format + credo + duplication + cycles + security + dialyzer + js + inline-styles + bundle)
make lint.dup                  # Duplicated Elixir code, tests included (ExDNA)
make lint.cycles              # Compile-time dependency cycles between modules (xref)
make lint.security             # Security problems (Sobelow); .sobelow-baseline.json lists the reviewed ones
make audit.deps                # Dependencies with known vulnerabilities (part of make ci, needs the network)
make lint.styles               # Enforce inline-style allowlist (no stray static style= attrs)
make audit.styles              # Advisory: report hardcoded styles worth moving to CSS/Tailwind
make lint.bundle               # Enforce frontend JS bundle size budgets (gzip)
make precommit                 # compile + format + test

# Targeted testing
mix test path/to/test.exs      # Single file
mix test path/to/test.exs:42   # Single test by line
make test.domain               # Domain app only
make test.web                  # Web app only
make test.failed               # Re-run failed tests
make test.unit                 # Only @moduletag :unit
make test.integration          # Only @moduletag :integration
make test.liveview             # Only @moduletag :liveview
make test.cover                # Coverage report
make sync.llm-fixtures         # Copy the recorded LLM answers of ReqLLM 1.33 again

# Database
make db.migrate                # Run pending migrations
make db.rollback               # Rollback last migration
make db.gen.migration NAME=x   # Generate migration
make db.reset                  # Drop + create + migrate + seed

# CI + Deploy (matches retro_hex_chat pattern; see Deployment section below)
make ci                        # Parallel CI: compile + lint + credo + duplication + security + tests + dialyzer
make ci.quick                  # CI without dialyzer
make deploy REF=main           # CI gate + parallel deploy to sun + moon
make deploy.sun  REF=main      # CI gate + deploy to production only
make deploy.moon REF=main      # CI gate + deploy to staging only
make deploy.skip-ci REF=main   # Deploy without running CI (already validated)

# Utilities
make routes                    # List all routes
make iex                       # Interactive console
make app.tree                  # OTP supervision tree
make docker.up                 # Start Docker services
make docker.down               # Stop Docker services
make docker.reset              # Reset Docker volumes
```

## Architecture

Umbrella app with strict domain/web separation. See `AGENTS.md` for full context map, inter-context dependencies, data flows, test patterns, and config differences.

## Self-hosted install

Blackboex is open source and self-hosted by default: no billing, plans or usage caps.
`docker compose up -d` (`compose.yml`) builds the image and runs it with PostgreSQL. No
setting is required, and that must stay true: a new setting needs a default that works.

- `docker-compose.dev.yml` is only for the dev/test databases (`make docker.up`)
- `rel/env.sh.eex` generates `SECRET_KEY_BASE`, `CLOAK_KEY` and the release cookie once, in `/data`
- `APP_URL` is the public URL. `force_ssl` (`config/prod.exs`) acts only when it is https,
  through `BlackboexWeb.PublicURL.http?/1`
- Email is optional (`SMTP_HOST`). Any flow that sends a link must also work without it
- `.env.example` lists every setting

## Deployment

> **Not deployed today.** Blackboex was removed from the infra repo on 2026-12-16 (database,
> secrets, certificates and dashboards). The process below is kept as reference: a new deploy
> is a new installation and first needs the app back in that repo. The `make` commands for the
> vault and logs belong to the infra repo.

Blackboex ships via **DeployEx** on two Hetzner servers managed by the
[`retro_hex_chat_infra`](https://github.com/rodrigomarchi/retro_hex_chat_infra)
Ansible repo (alongside `retro_hex_chat`, `rodrigomarchi`, etc.). Deploy is
**server-side**: the orchestrator scp's `scripts/deploy.sh` to the target and
the server builds the release with asdf+`mix release`.

**Hosts and domains:**

| Env | Host | IP | Domains | DeployEx dashboard |
|---|---|---|---|---|
| Production | sun | `178.156.247.214` | `blackboex.com`, `blackboex.app` | https://deployex.sun.retrohexchat.app/ |
| Staging | moon | `89.167.50.159` | `moon.blackboex.app`, `moon.blackboex.com` | https://deployex.moon.retrohexchat.app/ |

DeployEx admin credentials live in the infra vault (`vault_deployex_admin_password`).

**Standard flow (commit → push → deploy):**

```bash
git commit -am "..."           # commits MUST happen first (server pulls main)
git push
make deploy.moon REF=main      # staging first; runs CI locally then deploys
# validate https://moon.blackboex.app/
make deploy.sun  REF=main      # promote to production
```

**Anatomy of a deploy:**

1. `scripts/deploy_all.exs` runs `scripts/ci.exs` locally (compile + format
   + credo + tests + dialyzer + lint.js + JS tests, in parallel stages)
2. If CI passes, `scp scripts/deploy.sh <host>:~/deploy.sh` and `ssh ... bash ~/deploy.sh REF`
3. Server-side `deploy.sh`: `git fetch && git checkout REF` in `~/blackboex`,
   loads asdf, `mix release blackboex` (versions itself as
   `{mix_version}-{short_sha}`), copies the tarball to
   `~/releases/dist/blackboex/`, writes `~/releases/versions/blackboex/local/current.json`
4. DeployEx polls `current.json` every ~5 s, extracts the new release into
   `/var/lib/deployex/service/blackboex/blackboex-<random>/`, runs the
   `pre_commands` (= `eval Blackboex.Release.migrate`), then starts the BEAM.
   Phoenix listens on `base_port` (4006) or `base_port+1` (4007) — blue/green.
5. Nginx upstream points at both replica ports; once the new replica answers,
   DeployEx graceful-shuts the old one.

**Release env vars** come from `deployex.yaml` (per-app `env:` block in the
infra repo's `inventory/group_vars/all/vars.yml`). The block injects
`DATABASE_URL`, `SECRET_KEY_BASE`, `CLOAK_KEY`,
`RELEASE_COOKIE`, `PHX_HOST`, `PHX_SERVER`, `POOL_SIZE`,
`PLAYGROUND_BASE_URL`, and `DATABASE_SSL=false` (localhost Postgres). Secrets
themselves come from the infra vault under `vault_blackboex_*`. To change a
secret: `cd retro_hex_chat_infra && make vault-edit`, then on the same repo
`ansible -m template …` to re-render `/opt/deployex/deployex.yaml` and
`ansible … -m systemd -a "name=deployex state=restarted"`.

**Logs:** `ssh -p 2222 rodrigo@<ip> 'sudo tail -f /var/log/monitored-apps/blackboex/blackboex-*-stderr.log'`
or, from the infra repo, `make logs-blackboex`.

**Rollback:** redeploy with `REF=<old-tag-or-sha>`. DeployEx keeps the last
3 tarballs in `~/releases/dist/blackboex/`. Migrations are forward-only —
roll back a destructive migration manually via `bin/blackboex eval`.

**Things future agents commonly get wrong:**

- The Dockerfile is what self-hosters run (`compose.yml`). DeployEx does not use it:
  that deploy builds natively on the server with asdf.
- `.tool-versions` MUST match the server's asdf (currently
  `erlang 29.2.1 / elixir 1.20.5-otp-29 / nodejs 26.15.1`). The server doesn't auto-install
  new versions.
- `rel/overlays/bin/server` is the entrypoint deployex spawns; it runs
  `eval Blackboex.Release.migrate` then `bin/blackboex start`. Don't break it.
- Per-app secrets in `deployex.yaml` override the global env file —
  blackboex's `SECRET_KEY_BASE` does not collide with `retro_hex_chat`'s.
- After changing infra vars affecting blackboex env, re-render
  `/opt/deployex/deployex.yaml` (`ansible -m template`) and restart deployex —
  re-running the full `--tags deployex` triggers a deployex daemon rebuild
  (~10 min) which is almost never what you want.
- `MAILER_API_KEY` is no longer read. Email uses `SMTP_*`, and traces are exported
  only when `OTEL_EXPORTER_OTLP_ENDPOINT` is set.

## Development Workflow — Mandatory Rules

- **TDD mandatory** — Write tests FIRST, see them fail, then implement. No exceptions.
- **Always run `make test` + `make lint`** after every change. Fix ALL issues including pre-existing ones.
- **Zero warnings policy** — Never ignore Credo [D] design warnings. Never dismiss Dialyzer warnings without root cause investigation.
- **Living documentation** — Update AGENTS.md when adding/changing modules, functions, components, or patterns. Drift causes AI agents to generate wrong code.
- **Documentation is part of the task** — Every code change is INCOMPLETE until documentation is updated. Do NOT mark any task as done, do NOT move to the next step, do NOT respond with "done" until you have checked and updated:
  - New public function or `@spec` → add to `## Public API` table in the context's `AGENTS.md`
  - New module or context → create `AGENTS.md` for that directory; add entry to root `AGENTS.md` hierarchy
  - New LiveView component → add to `components/AGENTS.md` catalog with all attrs
  - New fixture function → update `CLAUDE.md` fixture table
  - New named setup helper → update `CLAUDE.md` named setups list
  - New JS hook → update `assets/js/hooks/AGENTS.md`
  - New on_mount hook → update `hooks/AGENTS.md`
  - New feature or screen → a page of the guide (`priv/samples/guide/`) and an example that works in the Examples project (`samples/AGENTS.md`)
  - New thing that opens, closes, protects or deletes something → `Audit.record/3` (`audit/AGENTS.md`)

## Code Style

- Every public function MUST have `@spec`
- LiveViews MUST be thin — delegate to domain contexts
- Credo strict mode enforced. `.credo.exs` lists the checks: new ones must find problems, not only taste
- Dialyzer from day one
- One esbuild/tailwind target: `blackboex_web`
- `use Blackboex.Schema` — use for ALL domain schemas (not `use Ecto.Schema` directly). Provides: `use Ecto.Schema`, `import Ecto.Changeset`, and `@primary_key false` (suitable for embedded/DTO schemas). Never use `use Ecto.Schema` directly in the domain app.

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
- Context facade: `Blackboex.Apis` (singular namespace)
- Sub-context: `Blackboex.Apis.Files`, `Blackboex.Apis.Versions`
- Query module: `Blackboex.Apis.FileQueries`, `Blackboex.Apis.VersionQueries`
- Schema: `Blackboex.Apis.Api`, `Blackboex.Apis.ApiFile` (singular)
- Worker: stays at current path, never rename (Oban jobs reference module name)

### Security
- `Blackboex.LLM.SecurityConfig` is the SINGLE source for allowed/prohibited modules
- Never duplicate these lists. Always reference `SecurityConfig`
- `.sobelow-baseline.json` and `hex/0` in `mix.exs` list reviewed findings, each with its reason. Fix a new
  finding. Only add it there when the code is safe and cannot change, and ask first

## Test Standards — Mandatory Rules

### Fixture-First Policy

Every schema that needs to be inserted in a test MUST use a fixture function — never create entities inline with `%Schema{} |> changeset |> Repo.insert`. The only exception is changeset validation tests that test the changeset itself without inserting.

**Fixture modules** (all auto-imported via `DataCase` and `ConnCase`):

| Module | Functions | Schemas |
|--------|-----------|---------|
| `AccountsFixtures` | `user_fixture/1`, `unconfirmed_user_fixture/1`, `user_scope_fixture/0,1`, `two_steps_fixture/1`, `app_code/1` | User, TwoSteps.Device |
| `OrganizationsFixtures` | `org_fixture/1`, `org_at_fixture/2`, `user_and_org_fixture/1`, `owner_fixture/1`, `org_member_fixture/1`, `create_user_and_org/1`, `create_org/1` | Organization, Membership |
| `OrgInvitationsFixtures` | `org_invitation_fixture/1`, `expired_org_invitation_fixture/1` | Invitation |
| `InstanceSettingsFixtures` | `instance_setting_fixture/0` | InstanceSetting |
| `ProjectsFixtures` | `project_fixture/1`, `project_membership_fixture/1`, `create_project/1` | Project, ProjectMembership |
| `ApisFixtures` | `api_fixture/1`, `api_key_fixture/2`, `invocation_log_fixture/1`, `metric_rollup_fixture/1`, `create_api/1`, `create_org_and_api/1` | Api, ApiKey, InvocationLog, MetricRollup |
| `ApiFilesFixtures` | `api_file_fixture/1`, `default_files_fixture/2`, `source_files_with_helpers/0`, `latest_revision/1` | ApiFile, ApiFileRevision |
| `FlowsFixtures` | `flow_fixture/1`, `flow_from_template_fixture/1`, `active_flow_fixture/1`, `flow_schedule_fixture/1`, `linear_definition/2`, `set_definition!/2`, `create_flow/1`, `create_active_flow/1`, `create_org_and_flow/1` | Flow, FlowSchedule |
| `FlowExecutionsFixtures` | `flow_execution_fixture/1`, `ended_execution_fixture/1`, `node_execution_fixture/1` | FlowExecution, NodeExecution |
| `ApprovalsFixtures` | `approval_fixture/1` | Approval |
| `TablesFixtures` | `table_fixture/1`, `row_fixture/2`, `create_table/1` | DataTable, Row |
| `FilesFixtures` | `file_fixture/1`, `age_file/2`, `png/0`, `pdf/0` | StoredFile |
| `KnowledgeFixtures` | `collection_fixture/1`, `document_fixture/2`, `create_collection/1` | Knowledge.Collection, Document |
| `InterfacesFixtures` | `form_fixture/1`, `chat_fixture/1` | Interface |
| `ProjectEnvVarsFixtures` | `project_env_var_fixture/1` | ProjectEnvVar |
| `LlmIntegrationsFixtures` | `llm_integration_fixture/1` | LLM.Integrations.Integration |
| `LlmFixtures` | `llm_usage_fixture/1`, `usage_attrs/1`, `stream_response_fixture/2`, `tool_calls_fixture/2`, `flow_or_examples/3`, `stub_objects/1` (not async) | LLM.Usage |
| `QualityFixtures` | `quality_case_fixture/1` | Quality.TestCase |
| `PagesFixtures` | `page_fixture/1`, `create_page/1`, `create_page_tree/1` | Page |
| `PlaygroundsFixtures` | `playground_fixture/1`, `create_playground/1` | Playground |
| `PlaygroundExecutionsFixtures` | `execution_fixture/1` | PlaygroundExecution |
| `AgentConversationsFixtures` | `agent_conversation_fixture/1`, `agent_run_fixture/1`, `agent_event_fixture/1`, `fix_proposal_fixture/1` | AgentConversation, AgentRun, AgentEvent (api, flow, page and playground subjects) |
| `PlansFixtures` | `plan_fixture/1`, `plan_task_fixture/1`, `approved_plan_fixture/1` | Plan, PlanTask |
| `MockDefaults` | `stub_llm_client/1` | — |

**Other test helpers:** `Blackboex.SchemaFields` (fields of a payload schema, import it),
`Blackboex.FailingLLMClient` (a provider that never answers), `Blackboex.FakeProvider` (a provider on
localhost that cuts, delays or refuses its answers, for the whole way of a call), `Blackboex.FakeDns` (the addresses
of names: `*.internal` is private), `Blackboex.FlowHttpStub` (answers the
HTTP nodes of flows, stub it with `Req.Test.stub/2`) and `webhook_post/3` in `ConnCase`.

### LLM Providers

Tests never reach the network: `Blackboex.NetworkGuard` and `ReqLLMFixtures.Redirect` raise.
Test an integration with a recorded answer, through `Blackboex.ReqLLMCase` and
`Blackboex.ReqLLMFixtures` (see `apps/blackboex/test/support/req_llm_fixtures/README.md`).
Use `Blackboex.LLM.ClientMock` when the provider does not matter.

### Named Setup Composition

Use composable named setups instead of inline setup blocks:

```elixir
# CORRECT — compose named setups
setup [:register_and_log_in_user, :create_org_and_api]

# WRONG — inline setup block duplicating fixture logic
setup %{user: user} do
  {:ok, %{organization: org}} = Organizations.create_organization(user, %{name: "Test"})
  {:ok, api} = Apis.create_api(%{...})
  %{org: org, api: api}
end
```

Available named setups:
- `:register_and_log_in_user` — creates user, logs in, returns `%{conn, user, scope}`
- `:create_user_and_org` — creates user + org, returns `%{user, org}`
- `:create_org` — creates org for existing user in context, returns `%{org}`
- `:create_api` — creates API for existing user + org, returns `%{api}`
- `:create_org_and_api` — creates org + API for existing user, returns `%{org, api}`
- `:create_project` — creates project for existing user + org, returns `%{project}`; if only user in context, also creates org and returns `%{org, project}`
- `:create_flow` — creates flow for existing user + org, returns `%{flow}`
- `:create_active_flow` — creates an active flow for existing user + org, returns `%{flow}`
- `:create_org_and_flow` — creates org + flow for existing user, returns `%{org, flow}`
- `:create_page` — creates page for existing user + org (optionally uses `:project` from context), returns `%{page}`
- `:create_page_tree` — creates root + 2 children + 1 grandchild pages for existing user + org + project, returns `%{root_page, child_1, child_2, grandchild}`
- `:create_playground` — creates playground for existing user + org (optionally uses `:project` from context), returns `%{playground}`
- `:create_table` — creates a table for the existing `:project` in context, returns `%{table}`
- `:create_collection` — creates a collection of documents for the existing `:project` in context, returns `%{collection}`
- `:create_plan` — creates a draft `Plan` for the existing `:project` in context, returns `%{plan}`
- `:create_plan_task` — creates a `PlanTask` (and a `Plan` if needed) for the existing context, returns `%{plan_task}` (and `%{plan}` if it had to create one)
- `:stub_llm_client` — stubs LLM mock with safe defaults

### Test Structure Rules

1. **No redundant imports** — `DataCase` auto-imports all fixtures, `Mox.verify_on_exit!`, `Ecto` helpers. `ConnCase` auto-imports all of that plus `Phoenix.LiveViewTest` and `LiveViewHelpers`
2. **No `import Mox` for verify only** — `Mox.verify_on_exit!` is automatic in DataCase. Only add `import Mox` if tests use `expect/3` or `stub/3` directly
3. **No `defp` helpers that duplicate fixture logic** — if you need `create_org`, `build_api`, `insert_log`, etc., use the shared fixture. If a fixture doesn't exist for a schema, create one
4. **New schema = new fixture** — when adding a new Ecto schema that will be inserted in tests, create the fixture function in the appropriate `*Fixtures` module BEFORE writing tests
5. **Specific names in setup** — if a test asserts on a specific name/slug, pass it to the fixture (`api_fixture(%{name: "My API"})`) instead of inlining the whole creation
6. **LiveView helpers** — use `assert_has(view, selector)` and `refute_has(view, selector)` from `LiveViewHelpers` instead of raw `has_element?`

## Dangerous Operations — Never Do This

- Compile user code outside the sandbox (`CodeGen.Compiler`)
- Use `String.to_atom/1` with external data — use Map lookup instead
- Skip ownership checks when fetching resources (IDOR vulnerability)
- Return internal error details to users — log internally, show generic message
- Use `==` to compare secrets — use `Plug.Crypto.secure_compare/2`
- Use `send(self(), :blocking_work)` for IO/network in LiveView — use `Task.async`
- Call domain modules directly from templates — go through context facades
- Run `Repo.get!` with session/external data — use `Repo.get` + pattern match
- Mark webhook as processed BEFORE handling — order is: check → process → mark

## Deep Reference

- `AGENTS.md` — hierarchical AI agent context (root + per-directory)
- `docs/architecture.md` — context diagrams, data flows, supervision tree, invariants
- `docs/gotchas.md` — consolidated gotchas

### AGENTS.md Hierarchy (always consult before generating code)

```
AGENTS.md                                          — Root: stack, structure, critical rules
├── apps/blackboex/AGENTS.md                       — Domain: context map, public APIs, invariants
│   ├── lib/blackboex/accounts/AGENTS.md           — Auth, Scope, UserToken, multi-tenancy
│   ├── lib/blackboex/apis/AGENTS.md               — Core entity, lifecycle, Registry, deployment
│   ├── lib/blackboex/agent/AGENTS.md              — API agent: examples from the request, code, checks (CodePipeline), on the unified Agents runtime
│   ├── lib/blackboex/agents/AGENTS.md             — Unified agent runtime: Engine/Session/ChainRunner/KickoffWorker/Topics + per-family Adapters
│   ├── lib/blackboex/code_gen/AGENTS.md           — Compiler, sandbox, validation
│   ├── lib/blackboex/agent_conversations/AGENTS.md — Unified conversation model: agent_conversations/runs/events
│   ├── lib/blackboex/docs/AGENTS.md               — DocGenerator, OpenAPI
│   ├── lib/blackboex/llm/AGENTS.md                — CircuitBreaker, RateLimiter, prompts
│   ├── lib/blackboex/organizations/AGENTS.md      — Multi-tenancy, memberships
│   ├── lib/blackboex/policy/AGENTS.md             — LetMe DSL, authorization
│   ├── lib/blackboex/telemetry/AGENTS.md          — OpenTelemetry, events
│   ├── lib/blackboex/testing/AGENTS.md            — TestRunner, validation
│   ├── lib/blackboex/approvals/AGENTS.md          — Decisions of people that flows wait for
│   ├── lib/blackboex/flow_schedules/AGENTS.md     — Flows that run by themselves: cadence, cron, time zones
│   ├── lib/blackboex/two_steps/AGENTS.md          — The second step of the login: app of codes, recovery codes
│   ├── lib/blackboex/quality/AGENTS.md            — Tests of what a flow answers: cases, checks, runs
│   ├── lib/blackboex/usage/AGENTS.md              — How much the flows and the APIs work
│   ├── lib/blackboex/history/AGENTS.md            — For how long a project keeps what happened
│   ├── lib/blackboex/samples/AGENTS.md            — The Examples project: guide of the product and working examples
│   ├── lib/blackboex/tables/AGENTS.md             — Data of a project: columns, rows, filters, CSV
│   ├── lib/blackboex/files/AGENTS.md             — Files of a project: references, limits, access, cleaning
│   ├── lib/blackboex/knowledge/AGENTS.md          — Documents that flows and AI search, and the sources of an answer
│   ├── lib/blackboex/interfaces/AGENTS.md         — Pages where people start a flow: forms and chats
│   ├── lib/blackboex/flow_agent/AGENTS.md         — Flow AI agent (NL → JSON)
│   ├── lib/blackboex/plans/AGENTS.md              — Plan before implementing: draft, approve, execute
│   └── lib/blackboex/audit/AGENTS.md              — Who did what in an organization, and how to record it
├── apps/blackboex_web/AGENTS.md                   — Web: routing, auth flow, plugs
│   ├── lib/blackboex_web/components/AGENTS.md     — FULL component catalog (ui + shared + editor)
│   ├── lib/blackboex_web/live/AGENTS.md           — LiveView patterns + catalog of all views
│   ├── lib/blackboex_web/plugs/AGENTS.md          — All custom plugs, composition order
│   └── lib/blackboex_web/controllers/AGENTS.md    — Controllers, UserAuth, hooks
```

**Rule:** Before generating code in ANY area, read the relevant AGENTS.md first. The component catalog (`components/AGENTS.md`) is especially critical — all UI must be compositions of existing components.
