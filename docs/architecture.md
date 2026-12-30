# Architecture Reference

How the main parts of Blackboex fit together. Function-level APIs live in the
`AGENTS.md` of each directory; this file covers the flows that cross them.

## Context Dependency Diagram

```mermaid
graph TD
    Facades["Agent / FlowAgent / PageAgent / PlaygroundAgent<br/>(facade per artifact)"]
    Agents["Agents<br/>(shared agent runtime)"]
    AgentConversations["AgentConversations<br/>(conversations, runs, events)"]
    Plans["Plans<br/>(plan before implementing)"]
    Proposals["ArtifactProposals<br/>(draft, review, accept)"]
    LLM["LLM<br/>(model interface)"]
    Apis["Apis<br/>(core entity)"]
    Flows["Flows"]
    Pages["Pages"]
    Playgrounds["Playgrounds"]
    FlowExecutor["FlowExecutor / FlowExecutions<br/>(run flows)"]
    CodeGen["CodeGen<br/>(compile, lint, sandbox)"]
    Testing["Testing"]
    Docs["Docs"]
    EnvVars["ProjectEnvVars<br/>(env vars)"]
    Tables["Tables<br/>(data of a project)"]
    Files["Files<br/>(content in the database)"]
    Knowledge["Knowledge<br/>(documents to search)"]
    Interfaces["Interfaces<br/>(forms, chats)"]
    Accounts["Accounts"]
    Organizations["Organizations"]
    Projects["Projects"]

    Facades --> Agents
    Agents --> AgentConversations
    Agents --> Plans
    Agents --> Proposals
    Agents --> LLM
    Agents --> CodeGen
    Agents --> Testing
    Agents --> Docs
    Proposals --> Apis
    Proposals --> Flows
    Proposals --> Pages
    Proposals --> Playgrounds
    Apis --> CodeGen
    CodeGen --> LLM
    FlowExecutor --> Flows
    FlowExecutor --> EnvVars
    FlowExecutor --> Tables
    FlowExecutor --> Files
    Tables --> Files
    FlowExecutor --> Knowledge
    Knowledge --> Files
    Knowledge --> LLM
    Pages --> Knowledge
    Interfaces --> Knowledge
    Interfaces --> FlowExecutor
    Interfaces --> Tables
    Interfaces --> Files
    Interfaces --> LLM
    CodeGen --> Tables
    Accounts --> Organizations
    Organizations --> Projects
```

`Policy`, `Audit` and `Telemetry` are used across contexts and are left out.

## Data Flow 1: Agent Run

All four artifacts (API, flow, page, playground) use the same runtime. Only the
adapter in `Blackboex.Agents.Adapters.*` changes.

```
User sends a message in an editor LiveView
  │
  ├─ Agent.start_edit/3 (or FlowAgent / PageAgent / PlaygroundAgent .start/3)
  │    └─ Agents.Engine.start/5 — validate message, authorize through the adapter
  │         └─ Oban: Agents.KickoffWorker (queue :agents)
  │
  ├─ KickoffWorker.perform/1
  │    ├─ AgentConversations.get_or_create_active_conversation/1
  │    ├─ AgentConversations.create_run/1 + first :user_message event
  │    ├─ broadcast {:agent_run_started, ...} on the subject topic
  │    └─ start Agents.Session (one GenServer per run)
  │
  ├─ Agents.Session
  │    ├─ LLM.available?(project_id)
  │    └─ Agents.ChainRunner in a supervised Task, killed on timeout
  │         ├─ plan mode:   adapter.plan_pipeline/3 → draft Plan, artifact untouched
  │         └─ direct mode: adapter.run_pipeline/3  → adapter.apply_result/2
  │              └─ API: Agent.CodePipeline (generate, format, compile, lint, test,
  │                 with fix loops and token/cost/time guardrails)
  │
  ├─ On success → pending ArtifactProposal (none when the flow agent only explains)
  └─ LiveView
       ├─ {:agent_run_completed, %{run_id, result}} → shows the draft for review
       └─ {:agent_run_failed, %{run_id, reason}}    → shows a generic error

User reviews the draft
  ├─ ArtifactProposals.accept_proposal/3 → the only step that changes the artifact
  └─ ArtifactProposals.reject_proposal/3 → artifact stays as it was
```

PubSub topics and messages are defined in `Blackboex.Agents.Topics`; see
`apps/blackboex/lib/blackboex/agents/AGENTS.md`.

## Data Flow 2: API Invocation

```
HTTP /api/:org_slug/:project_slug/:api_slug/*
  │
  ├─ BlackboexWeb.Plugs.DynamicApiRouter
  │    ├─ Resolve the compiled module
  │    │    ├─ Apis.Registry (ETS)
  │    │    └─ Fallback: compile from the database and register
  │    │         (only status "compiled" or "published"; anything else → 404)
  │    ├─ docs | openapi.json | openapi.yaml → ApiDocsPlug, stops here
  │    │
  │    ├─ Rate limit before auth: 100/min per IP, 1000/min per API → 429
  │    │    (compiled but not published: 20/min per IP, no key, and
  │    │     404 for anyone without access to the project)
  │    ├─ ApiAuth: Authorization: Bearer or X-API-Key → 401
  │    ├─ Rate limit per API key: api_key.rate_limit, default 60/min → 429
  │    │
  │    ├─ ProjectEnvVars.load_runtime_map/1 → Sandbox (:env), read with env("NAME")
  │    ├─ CodeGen.Sandbox.execute_plug/3
  │    │    ├─ runs the module in its own process, with heap and 30 s limits
  │    │    ├─ the module writes its response to memory (BufferedConnAdapter)
  │    │    └─ the request process sends that response to the client
  │    │         (timeout → 504, memory → 503, exception → 500)
  │    │
  │    └─ Telemetry event + Apis.Analytics.log_invocation/1
  │
  └─ JSON response
```

## Data Flow 3: Flow Execution

```
POST /webhooks/flows/:org_id/:project_id/:flow_slug
  ├─ sync flow  → FlowExecutor.execute_sync/2 → response in the same request
  ├─ async flow → FlowExecutor.execute_async/2 → Oban: Workers.FlowExecutionWorker
  └─ halted flow → POST .../executions/:execution_id/resume/:event_type

All of them: FlowExecutor.execute/1 → claim (lease) → Runner → each node is saved → end or halt
Deploy or crash: the lease expires → FlowExecutionWorker (each minute) → execute/1 again
```

A flow is a tree, and `execute/1` only runs the nodes that are not saved yet. So a new flow,
one that got its webhook and one that a deploy interrupted follow the same path. The node that
was running when the process died runs again: POST and PATCH requests carry an
`Idempotency-Key` that does not change.

Running again and testing use the same path: `FlowExecutor.Replay` creates an execution, copies the
results that are still valid, and `execute/1` does the rest. The test of a fix answers the calls to
the outside with what was saved, and stops where there is no answer.

## Supervision Tree

Children in start order.

```
Blackboex.Application
  ├─ Blackboex.Vault                      (before Repo: encrypted fields need it)
  ├─ Blackboex.PromEx
  ├─ Blackboex.Repo
  ├─ Oban
  ├─ DNSCluster
  ├─ Phoenix.PubSub                       (Blackboex.PubSub)
  ├─ Task.Supervisor                      (Blackboex.TaskSupervisor)
  ├─ Task.Supervisor                      (Blackboex.SandboxTaskSupervisor)
  ├─ Task.Supervisor                      (Blackboex.LoggingSupervisor, max 1000)
  ├─ Blackboex.Apis.Registry
  ├─ Blackboex.LLM.CircuitBreaker
  ├─ Registry                             (Blackboex.Agents.SessionRegistry)
  └─ DynamicSupervisor                    (Blackboex.Agents.SessionSupervisor, max 200)

BlackboexWeb.Application
  ├─ TwMerge.Cache
  ├─ BlackboexWeb.PromEx
  ├─ BlackboexWeb.Telemetry
  ├─ BlackboexWeb.RateLimiterBackend
  ├─ BlackboexWeb.BeamMonitor
  ├─ BlackboexWeb.SetupTokens
  └─ BlackboexWeb.Endpoint
```

## Oban Configuration

| Worker | Queue (concurrency) | Schedule | Max attempts |
|--------|---------------------|----------|--------------|
| `Blackboex.Agents.KickoffWorker` | agents (10) | On demand, and each minute to end the runs that a crash interrupted | 1 |
| `Blackboex.Workers.FlowExecutionWorker` | flows (5) | On demand, and each minute (`* * * * *`) to continue interrupted flows, start the scheduled ones and close the approvals whose time ended | 3 |
| `Blackboex.Apis.MetricRollupWorker` | analytics (5) | Hourly (`0 * * * *`) | 3 |

## System Invariants

1. **Domain purity** — `apps/blackboex` does not depend on Phoenix (only on `phoenix_pubsub`)
2. **Scope threading** — authenticated operations receive a `%Scope{}` with user, organization and project
3. **Append-only history** — `AgentEvent` rows are never updated or deleted
4. **Review before apply** — agent output changes an artifact only through `ArtifactProposals.accept_proposal/3`
5. **Advisory locks** — `pg_advisory_xact_lock` serializes API and flow creation per organization
6. **Circuit breaker** — per LLM integration: 5 failures in 60 s open it; it retries after 30 s and closes after 2 successes
7. **Sandbox isolation** — user code runs in its own process, with heap and time limits
8. **Constant-time comparison** — `Plug.Crypto.secure_compare/2` for every secret
9. **Flows always end** — an execution runs under a lease, and any other process continues it when the lease expires
10. **Tenant coherence** — composite foreign keys keep `project_id` and `organization_id` consistent
