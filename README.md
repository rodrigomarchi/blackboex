# Blackboex

**Open-source, self-hosted automation platform built with Elixir. Describe the process: the AI builds it, runs it and repairs it, on your server.**

Build workflows in a visual editor, turn a description into a live HTTP API, and keep scripts and docs next to them. Blackboex runs on your own server with your own AI key. There are no plans, usage limits or paid features.

## Install

You need Docker with Compose 2.24 or newer.

```bash
git clone https://github.com/rodrigomarchi/blackboex.git
cd blackboex
docker compose up -d
```

The first run builds the image, which takes a few minutes. Then open http://localhost:4010 and create your account.

To use the AI features, add an LLM provider in the project's **Settings → LLM Integrations**: a cloud API or a local server such as Ollama. Everything else works without one.

### Settings

No setting is required. To change one, copy [`.env.example`](.env.example) to `.env`, edit it and run `docker compose up -d` again.

| Variable | Default | Description |
|----------|---------|-------------|
| `APP_URL` | `http://localhost:4010` | Public address, used in links |
| `PORT` | `4010` | Port published on the host |
| `SMTP_HOST`, `SMTP_PORT`, `SMTP_USERNAME`, `SMTP_PASSWORD`, `MAIL_FROM` | none | Email. Without it, you share invitations as links |
| `MAX_FILE_MB`, `MAX_PROJECT_FILES_MB` | `25`, `5000` | The size of one file, and the space for all the files of a project |
| `PRIVATE_HOSTS` | none | Hosts of your private network that flows and playgrounds can call |
| `OTEL_EXPORTER_OTLP_ENDPOINT` | none | OpenTelemetry collector that receives traces |

To serve it on a domain, set `APP_URL=https://your-domain` and put a reverse proxy that terminates TLS (Caddy, nginx, Traefik) in front of the port. The proxy must support WebSockets and send `x-forwarded-proto` and `x-forwarded-for`.

### Update

```bash
git pull
docker compose up -d --build
```

Database migrations run when the app starts.

### Back up

Back up both volumes: the database, which also holds the files, and `data`, which holds the generated encryption key. Without that key, the API keys saved in the database cannot be read.

```bash
docker compose exec db pg_dump -U blackboex blackboex > blackboex.sql
docker compose exec app cat /data/secrets.env > secrets.env
```

## Features

- **Natural language → live API** — describe what your endpoint should do; the AI agent generates and deploys it
- **Visual flow editor** — build multi-step workflows with a drag-and-drop interface (Drawflow-based)
- **Forms and chats** — pages where people start a flow, with or without an account
- **Approvals** — a flow, or its AI, waits for the decision of a person, also one without an account, with a link
- **Schedules** — flows that run by themselves
- **Tables** — data that people, flows, AI and APIs share
- **Files** — photos, PDF and documents in forms, chats, flows and tables, read by the AI
- **Knowledge** — chats and flows answer from your documents, and say which ones. PDF, Word, HTML, texts and pages
- **Find and repair** — run again from any step, test one step, go back a version, or let the AI fix it
- **Playgrounds** — interactive sandbox to test and iterate on AI-generated code in real time
- **Pages** — markdown-based content pages with an AI-assisted editor
- **Guide inside the product** — it explains every screen, with examples that you can open and run
- **Multi-tenant** — organizations, projects, and role-based access control out of the box
- **Observability** — OpenTelemetry tracing, Prometheus metrics, structured JSON logging

## Stack

| Layer | Technology |
|-------|-----------|
| Language | Elixir 1.20+ / OTP 29+ |
| Web | Phoenix 1.8+ / LiveView 1.2+ |
| Database | PostgreSQL 16+ via Ecto |
| AI | ReqLLM: 50+ providers, such as Anthropic, OpenAI, DeepSeek, Gemini and Ollama (per-project keys) |
| Jobs | Oban |
| Frontend | Tailwind CSS + esbuild |
| Components | shadcn-style components |
| HTTP server | Bandit |

## Development

You need Docker and the Elixir, Erlang and Node.js versions in `.tool-versions` ([asdf](https://asdf-vm.com) or [mise](https://mise.jdx.dev) install them).

```bash
make setup     # databases in Docker, dependencies, migrations
make server    # http://localhost:4010
```

## Common Commands

```bash
make server          # Dev server (localhost:4010)
make test            # Full test suite
make lint            # format + credo + dialyzer
make precommit       # compile + format + test

make db.migrate      # Run pending migrations
make db.reset        # Drop + create + migrate + seed
make routes          # List all routes
make iex             # Interactive console

make docker.up       # Start the development databases
make docker.down     # Stop Docker services
```

## Architecture

Blackboex is an **Elixir umbrella application** with strict domain/web separation:

```
apps/
├── blackboex/        # Domain app — zero Phoenix deps
│   ├── accounts/     # Auth, users, sessions
│   ├── apis/         # Core entity: AI-generated APIs
│   ├── flows/        # Visual workflow engine
│   ├── agent/        # AI pipeline orchestration
│   ├── organizations/ # Multi-tenancy
│   ├── projects/     # Project grouping within orgs
│   ├── playgrounds/  # Interactive code sandboxes
│   └── pages/        # Markdown content pages
└── blackboex_web/    # Web app — Phoenix, LiveView
    ├── live/         # LiveView pages
    └── components/   # shadcn-style + shared components
```

Each domain context follows a **facade + Queries + sub-context** pattern. See [`AGENTS.md`](AGENTS.md) for the full context map and [`docs/architecture.md`](docs/architecture.md) for data flows and invariants.

## Contributing

Read [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request.

## License

[MIT](LICENSE) — Copyright (c) 2026 Rodrigo Marchi
