.PHONY: help setup deps server stress-server iex routes app.tree \
       e2e e2e.stress e2e.full-stress \
       e2e.browser e2e.browser.headless e2e.browser.ui \
       e2e.browser.feature e2e.browser.feature.headed \
       e2e.browser.feature.reset e2e.browser.feature.reset.headed \
       e2e.browser.agent-apis e2e.browser.agent-apis.headed \
       e2e.browser.agent-pages e2e.browser.agent-pages.headed \
       e2e.browser.agent-playgrounds e2e.browser.agent-playgrounds.headed \
       e2e.browser.install \
       e2e.browser.db.setup e2e.browser.db.reset \
       test test.unit test.integration sync.llm-fixtures test.liveview test.all test.cover test.cover.all \
       test.domain test.web test.failed test.file test.line test.seed test.js test.js.watch \
       lint lint.js lint.js.fix lint.styles lint.bundle lint.dup lint.cycles lint.security audit.styles audit.deps format format.check credo dialyzer precommit compile \
       ci ci.quick \
       assets.setup assets.build assets.deploy \
       clean clean.deps clean.build clean.all \
       deps.tree deps.update deps.unlock \
       db.setup db.create db.migrate db.rollback db.reset db.seed db.gen.migration \
       docker.up docker.down docker.ps docker.logs docker.reset docker.stop \
       observability observability.down \
       deploy deploy.sun deploy.moon deploy.skip-ci deploy-sun deploy-moon

DOMAIN_APP = apps/blackboex
WEB_APP    = apps/blackboex_web

help: ## Show this help
	@grep -E '^[a-zA-Z_\.-]+:.*?## .*$$' $(MAKEFILE_LIST) | \
		awk 'BEGIN {FS = ":.*?## "}; {printf "\033[36m%-24s\033[0m %s\n", $$1, $$2}'

# ── Docker ─────────────────────────────────────────────────────────────
docker.up: ## Start PostgreSQL containers (dev + test)
	docker compose -f docker-compose.dev.yml up -d

docker.down: ## Stop and remove PostgreSQL containers
	docker compose -f docker-compose.dev.yml down

docker.stop: ## Stop PostgreSQL containers (keep data)
	docker compose -f docker-compose.dev.yml stop

docker.ps: ## Show running container status
	docker compose -f docker-compose.dev.yml ps

docker.logs: ## Tail PostgreSQL container logs
	docker compose -f docker-compose.dev.yml logs -f

docker.reset: ## Destroy containers and volumes (fresh start)
	docker compose -f docker-compose.dev.yml down -v

# ── Observability ─────────────────────────────────────────────────────
observability: ## Start observability stack (Prometheus, Grafana, Loki, Tempo)
	docker compose -f docker-compose.observability.yml up -d

observability.down: ## Stop observability stack
	docker compose -f docker-compose.observability.yml down

# ── Setup ──────────────────────────────────────────────────────────────
setup: docker.up deps db.setup ## First-time project setup (docker + deps + db + assets)
	@echo ""
	@echo "Setup complete. Open http://localhost:4010 to complete first-run setup."
	@echo ""

deps: ## Install Elixir and JavaScript dependencies
	mix deps.get
	npm ci --prefix $(WEB_APP)/assets

# ── Database ───────────────────────────────────────────────────────────
db.setup: ## Create database, run migrations, and seed
	mix ecto.setup

db.create: ## Create the database
	mix ecto.create

db.migrate: ## Run pending migrations
	mix ecto.migrate

db.rollback: ## Rollback the last migration
	mix ecto.rollback

db.reset: ## Drop, create, migrate, and seed the database
	mix ecto.reset

db.seed: ## Run seed script
	mix run $(DOMAIN_APP)/priv/repo/seeds.exs

db.gen.migration: ## Generate a migration (usage: make db.gen.migration NAME=create_foo)
	mix ecto.gen.migration $(NAME)

# ── Server ─────────────────────────────────────────────────────────────
server: ## Start Phoenix dev server at localhost:4010
	mix phx.server

stress-server: ## Start Phoenix without code reloader + high fd/db limits (for stress tests)
	ulimit -n 65536 && DISABLE_CODE_RELOAD=true DB_POOL_SIZE=200 mix phx.server

iex: ## Start Phoenix dev server inside IEx
	iex -S mix phx.server

routes: ## List all application routes
	mix phx.routes BlackboexWeb.Router

# ── Tests ──────────────────────────────────────────────────────────────
test: ## Run full test suite
	mix test

test.unit: ## Run unit tests only
	cd $(DOMAIN_APP) && mix test --only unit

test.integration: ## Run integration tests only
	cd $(DOMAIN_APP) && mix test --only integration

sync.llm-fixtures: ## Copy the recorded provider answers of the installed ReqLLM
	./scripts/sync_req_llm_fixtures.sh

test.liveview: ## Run LiveView tests only
	cd $(WEB_APP) && mix test --only liveview

test.all: ## Run ALL tests (including slow tags)
	mix test --include integration --include liveview --include slow

test.cover: ## Run tests with coverage report
	mix test --cover

test.cover.all: ## Run ALL tests with coverage (incl. integration + liveview + slow)
	mix test --include integration --include liveview --include slow --cover

test.seed: ## Run tests with a specific seed (usage: make test.seed SEED=12345)
	mix test --seed $(SEED)

test.domain: ## Run domain app tests only
	cd $(DOMAIN_APP) && mix test

test.web: ## Run web app tests only
	cd $(WEB_APP) && mix test

test.failed: ## Re-run only previously failed tests
	mix test --failed

test.file: ## Run a specific test file (usage: make test.file FILE=path/to/test.exs)
	mix test $(FILE)

test.line: ## Run a specific test by file:line (usage: make test.line TARGET=path/to/test.exs:42)
	mix test $(TARGET)

test.js: ## Run JavaScript tests (Vitest)
	npm test --prefix $(WEB_APP)/assets

test.js.watch: ## Run JavaScript tests in watch mode
	npm run test:watch --prefix $(WEB_APP)/assets

# ── E2E Scripts ────────────────────────────────────────────────────────
e2e: ## Run full e2e suite (requires make server)
	mix run apps/blackboex/priv/scripts/e2e_flows.exs

e2e.stress: ## Run normal + per-flow stress (requires make stress-server)
	ulimit -n 65536 && DISABLE_CODE_RELOAD=true DB_POOL_SIZE=200 mix run apps/blackboex/priv/scripts/e2e_flows.exs -- --stress

e2e.full-stress: ## Run all flows in parallel max stress (requires make stress-server)
	ulimit -n 65536 && DISABLE_CODE_RELOAD=true DB_POOL_SIZE=200 mix run apps/blackboex/priv/scripts/e2e_flows.exs -- --full-stress --requests 200 --concurrency 50

# ── Browser E2E (Playwright) ──────────────────────────────────────────
e2e.browser: e2e.browser.db.reset ## Run Playwright with VISIBLE browser + slow-mo
	MIX_ENV=e2e mix esbuild blackboex_web
	MIX_ENV=e2e mix tailwind blackboex_web
	cd e2e && SLOW_MO=$${SLOW_MO:-300} npm run test:headed

e2e.browser.headless: e2e.browser.db.reset ## Run Playwright headless
	MIX_ENV=e2e mix esbuild blackboex_web
	MIX_ENV=e2e mix tailwind blackboex_web
	cd e2e && npm test

e2e.browser.ui: e2e.browser.db.reset ## Run Playwright in interactive UI mode
	MIX_ENV=e2e mix esbuild blackboex_web
	MIX_ENV=e2e mix tailwind blackboex_web
	cd e2e && npm run test:ui

e2e.browser.feature: ## Run one Playwright feature headless without DB reset (FEATURE=pages)
	@test -n "$(FEATURE)" || (cd e2e && npm run test:feature -- --list; echo "Usage: make e2e.browser.feature FEATURE=pages"; exit 1)
	MIX_ENV=e2e mix esbuild blackboex_web
	MIX_ENV=e2e mix tailwind blackboex_web
	cd e2e && npm run test:feature -- $(FEATURE)

e2e.browser.feature.headed: ## Run one Playwright feature headed without DB reset (FEATURE=playgrounds)
	@test -n "$(FEATURE)" || (cd e2e && npm run test:feature -- --list; echo "Usage: make e2e.browser.feature.headed FEATURE=playgrounds"; exit 1)
	MIX_ENV=e2e mix esbuild blackboex_web
	MIX_ENV=e2e mix tailwind blackboex_web
	cd e2e && SLOW_MO=$${SLOW_MO:-300} npm run test:feature:headed -- $(FEATURE)

e2e.browser.feature.reset: ## Reset DB, then run one Playwright feature headless (FEATURE=onboarding)
	@test -n "$(FEATURE)" || (cd e2e && npm run test:feature -- --list; echo "Usage: make e2e.browser.feature.reset FEATURE=onboarding"; exit 1)
	MIX_ENV=e2e mix ecto.drop --quiet --force --force-drop
	MIX_ENV=e2e mix ecto.create --quiet
	MIX_ENV=e2e mix ecto.migrate --quiet
	MIX_ENV=e2e mix esbuild blackboex_web
	MIX_ENV=e2e mix tailwind blackboex_web
	cd e2e && npm run test:feature -- $(FEATURE)

e2e.browser.feature.reset.headed: ## Reset DB, then run one Playwright feature headed (FEATURE=onboarding)
	@test -n "$(FEATURE)" || (cd e2e && npm run test:feature -- --list; echo "Usage: make e2e.browser.feature.reset.headed FEATURE=onboarding"; exit 1)
	MIX_ENV=e2e mix ecto.drop --quiet --force --force-drop
	MIX_ENV=e2e mix ecto.create --quiet
	MIX_ENV=e2e mix ecto.migrate --quiet
	MIX_ENV=e2e mix esbuild blackboex_web
	MIX_ENV=e2e mix tailwind blackboex_web
	cd e2e && SLOW_MO=$${SLOW_MO:-300} npm run test:feature:headed -- $(FEATURE)

e2e.browser.agent-apis: ## Costly real API Agent E2E (requires E2E_ANTHROPIC_API_KEY)
	@test -n "$$E2E_ANTHROPIC_API_KEY" || (echo "Set E2E_ANTHROPIC_API_KEY to run real-agent E2E."; exit 1)
	E2E_RUN_REAL_AGENTS=1 $(MAKE) e2e.browser.feature.reset FEATURE=agent-apis

e2e.browser.agent-apis.headed: ## Costly headed real API Agent E2E (requires E2E_ANTHROPIC_API_KEY)
	@test -n "$$E2E_ANTHROPIC_API_KEY" || (echo "Set E2E_ANTHROPIC_API_KEY to run real-agent E2E."; exit 1)
	E2E_RUN_REAL_AGENTS=1 $(MAKE) e2e.browser.feature.reset.headed FEATURE=agent-apis

e2e.browser.agent-pages: ## Costly real Page Agent E2E (requires E2E_ANTHROPIC_API_KEY)
	@test -n "$$E2E_ANTHROPIC_API_KEY" || (echo "Set E2E_ANTHROPIC_API_KEY to run real-agent E2E."; exit 1)
	E2E_RUN_REAL_AGENTS=1 $(MAKE) e2e.browser.feature.reset FEATURE=agent-pages

e2e.browser.agent-pages.headed: ## Costly headed real Page Agent E2E (requires E2E_ANTHROPIC_API_KEY)
	@test -n "$$E2E_ANTHROPIC_API_KEY" || (echo "Set E2E_ANTHROPIC_API_KEY to run real-agent E2E."; exit 1)
	E2E_RUN_REAL_AGENTS=1 $(MAKE) e2e.browser.feature.reset.headed FEATURE=agent-pages

e2e.browser.agent-playgrounds: ## Costly real Playground Agent E2E (requires E2E_ANTHROPIC_API_KEY)
	@test -n "$$E2E_ANTHROPIC_API_KEY" || (echo "Set E2E_ANTHROPIC_API_KEY to run real-agent E2E."; exit 1)
	E2E_RUN_REAL_AGENTS=1 $(MAKE) e2e.browser.feature.reset FEATURE=agent-playgrounds

e2e.browser.agent-playgrounds.headed: ## Costly headed real Playground Agent E2E (requires E2E_ANTHROPIC_API_KEY)
	@test -n "$$E2E_ANTHROPIC_API_KEY" || (echo "Set E2E_ANTHROPIC_API_KEY to run real-agent E2E."; exit 1)
	E2E_RUN_REAL_AGENTS=1 $(MAKE) e2e.browser.feature.reset.headed FEATURE=agent-playgrounds

e2e.browser.install: ## First-time: install Playwright deps + Chromium
	cd e2e && npm install
	cd e2e && npm run install:browsers

e2e.browser.db.setup: ## First-time: create + migrate the blackboex_e2e database
	MIX_ENV=e2e mix ecto.create
	MIX_ENV=e2e mix ecto.migrate

e2e.browser.db.reset: ## Reset the dedicated blackboex_e2e database
	MIX_ENV=e2e mix ecto.drop --quiet --force --force-drop
	MIX_ENV=e2e mix ecto.create --quiet
	MIX_ENV=e2e mix ecto.migrate --quiet

# ── Static Analysis ───────────────────────────────────────────────────
lint: format.check credo lint.dup lint.cycles lint.security dialyzer lint.js lint.styles lint.bundle ## Run all static analysis checks

format: ## Auto-format all source files
	mix format
	npm run format --prefix $(WEB_APP)/assets

format.check: ## Check formatting without modifying files
	mix format --check-formatted
	npm run format:check --prefix $(WEB_APP)/assets

credo: ## Run Credo linter (strict mode)
	mix credo --strict

lint.cycles: ## Find compile-time dependency cycles between modules
	mix xref graph --format cycles --label compile-connected --fail-above 0

lint.dup: ## Find duplicated Elixir code, tests included (ExDNA)
	mix ex_dna $(DOMAIN_APP)/lib $(WEB_APP)/lib $(DOMAIN_APP)/test $(WEB_APP)/test

lint.security: ## Find security problems (Sobelow); .sobelow-baseline.json has the reviewed ones
	@# --no-router: the domain app has none. The router of the web app is still checked
	mix sobelow --workspace --no-router --compact --strict --exit low \
		--baseline .sobelow-baseline.json

audit.deps: ## Find dependencies with known vulnerabilities (needs the network)
	mix hex.audit
	npm audit --prefix $(WEB_APP)/assets

dialyzer: ## Run Dialyzer type checker
	mix dialyzer

lint.js: ## Run ESLint + Prettier check on JS
	npm run lint --prefix $(WEB_APP)/assets
	npm run format:check --prefix $(WEB_APP)/assets

lint.js.fix: ## Auto-fix ESLint + Prettier issues
	npm run lint:fix --prefix $(WEB_APP)/assets
	npm run format --prefix $(WEB_APP)/assets

lint.styles: ## Enforce the inline-style allowlist (no stray static style= attrs)
	@mix lint.inline_styles

audit.styles: ## Advisory: report all hardcoded styles worth migrating to CSS/Tailwind
	@mix audit.styles

lint.bundle: ## Enforce frontend JS bundle size budgets
	npm run bundle:budget --prefix $(WEB_APP)/assets

precommit: ## Run pre-commit pipeline (compile + format + test)
	mix precommit

ci: ## Run all CI checks locally with maximum parallelism
	elixir scripts/ci.exs

ci.quick: ## Run CI checks without dialyzer (faster iteration)
	elixir scripts/ci.exs --quick

compile: ## Compile with warnings as errors
	mix compile --warnings-as-errors

app.tree: ## Show OTP application supervision tree
	mix app.tree --app blackboex

# ── Assets ─────────────────────────────────────────────────────────────
assets.setup: ## Install esbuild and tailwind
	mix esbuild.install --if-missing
	mix tailwind.install --if-missing

assets.build: ## Build JS/CSS assets for development
	mix esbuild blackboex_web
	mix tailwind blackboex_web

assets.deploy: ## Build and minify assets for production
	mix assets.deploy

# ── Cleanup ────────────────────────────────────────────────────────────
clean: ## Clean compiled artifacts
	mix clean

clean.deps: ## Remove all fetched dependencies
	mix deps.clean --all

clean.build: ## Remove _build directory
	rm -rf _build

clean.all: clean.build clean.deps ## Full clean (build + deps)
	rm -rf $(WEB_APP)/priv/static/assets

# ── Introspection ─────────────────────────────────────────────────────
deps.tree: ## Show dependency tree
	mix deps.tree

deps.update: ## Update all dependencies
	mix deps.update --all

deps.unlock: ## Remove unused dependencies from lock file
	mix deps.unlock --unused

# ── Deploy ────────────────────────────────────────────────────────────
# `scripts/deploy_all.exs` orchestrates: run CI locally (scripts/ci.exs),
# scp scripts/deploy.sh to the target, then ssh+bash it. Server-side build
# via asdf+mix release drops tarball + current.json under ~/releases for
# DeployEx to pick up automatically.
REF ?= main
SSH_PORT ?= 2222
DEPLOY_USER ?= rodrigo
SUN_IP ?= 178.156.247.214
MOON_IP ?= 89.167.50.159

DEPLOY_ENV = SSH_PORT=$(SSH_PORT) DEPLOY_USER=$(DEPLOY_USER) SUN_IP=$(SUN_IP) MOON_IP=$(MOON_IP)

deploy: ## CI + deploy to both environments in parallel — usage: make deploy REF=main
	$(DEPLOY_ENV) elixir scripts/deploy_all.exs --ref $(REF)

deploy.sun: ## CI + deploy to production only — usage: make deploy.sun REF=main
	$(DEPLOY_ENV) elixir scripts/deploy_all.exs --ref $(REF) --only sun

deploy.moon: ## CI + deploy to staging only — usage: make deploy.moon REF=main
	$(DEPLOY_ENV) elixir scripts/deploy_all.exs --ref $(REF) --only moon

deploy.skip-ci: ## Deploy to both WITHOUT running CI first (use after pre-validated runs)
	$(DEPLOY_ENV) elixir scripts/deploy_all.exs --ref $(REF) --skip-ci

deploy-sun: deploy.sun ## Alias for deploy.sun
deploy-moon: deploy.moon ## Alias for deploy.moon
