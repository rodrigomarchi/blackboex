# AGENTS.md — Domain App (blackboex)

Pure business logic. No Phoenix dependency except `phoenix_pubsub`. All contexts accessed via facade modules.

Each context has its own AGENTS.md — **read it before generating code in that area.**

## Context Map

| Context | Facade | Key Schemas | Query Module |
|---------|--------|-------------|--------------|
| **Accounts** | `Blackboex.Accounts` | User, UserToken, Scope | `UserQueries` |
| **TwoSteps** | `Blackboex.TwoSteps` | Device | — |
| **Organizations** | `Blackboex.Organizations` | Organization, Membership, Invitation | `OrganizationQueries` |
| **Settings** | `Blackboex.Settings` | InstanceSetting | — |
| **Onboarding** | `Blackboex.Onboarding` | — | — |
| **Apis** | `Blackboex.Apis` | Api, ApiKey, ApiVersion, ApiFile | `ApiQueries`, `FileQueries`, `VersionQueries` |
| **ArtifactProposals** | `Blackboex.ArtifactProposals` | ArtifactProposal | `ArtifactProposalQueries` |
| **Flows** | `Blackboex.Flows` | Flow, FlowVersion | `FlowQueries`, `VersionQueries` |
| **FlowExecutions** | `Blackboex.FlowExecutions` | FlowExecution, NodeExecution | `FlowExecutionQueries` |
| **ProjectEnvVars** | `Blackboex.ProjectEnvVars` | ProjectEnvVar | `ProjectEnvVarQueries` |
| **Projects** | `Blackboex.Projects` | Project, ProjectMembership | `ProjectQueries` |
| **Samples** | `Blackboex.Samples` | `Samples.Workspace`, `Samples.Manifest` | — |
| **Plans** | `Blackboex.Plans` | Plan, PlanTask | `PlanQueries` |
| **AgentConversations** | `Blackboex.AgentConversations` | AgentConversation, AgentRun, AgentEvent | `AgentConversationQueries` |
| **Agents** | `Blackboex.Agents.Engine` | — | — |
| **Agent** (API) | `Blackboex.Agent` | — | — |
| **FlowAgent** | `Blackboex.FlowAgent` | — | — |
| **PageAgent** | `Blackboex.PageAgent` | — | — |
| **PlaygroundAgent** | `Blackboex.PlaygroundAgent` | — | — |
| **Pages** | `Blackboex.Pages` | Page | `PageQueries` |
| **Playgrounds** | `Blackboex.Playgrounds` | Playground, PlaygroundExecution | `PlaygroundQueries` |
| **FlowSchedules** | `Blackboex.FlowSchedules` | FlowSchedule | `FlowScheduleQueries` |
| **Quality** | `Blackboex.Quality` | TestCase, Run, Result | `QualityQueries` |
| **History** | `Blackboex.History` | none: executions, calls of APIs, test requests and agent runs | `HistoryQueries` |
| **Approvals** | `Blackboex.Approvals` | Approval | `ApprovalQueries` |
| **Tables** | `Blackboex.Tables` | DataTable, Column (embedded), Row | `TableQueries` |
| **Files** | `Blackboex.Files` | StoredFile, FileUse | `FileQueries` |
| **Knowledge** | `Blackboex.Knowledge` | Collection, Document, Piece | `KnowledgeQueries` |
| **Interfaces** | `Blackboex.Interfaces` | Interface, FormField (embedded) | `InterfaceQueries` |
| **FlowExecutor** | `Blackboex.FlowExecutor` | — | — |
| **Eval** | `Blackboex.Eval` | — | — |
| **CodeGen** | `Blackboex.CodeGen` | — | — |
| **LLM** | `Blackboex.LLM` | Usage | — |
| **Testing** | `Blackboex.Testing` | TestSuite, TestRequest | `TestingQueries` |
| **Docs** | `Blackboex.Docs` | — | — |
| **Audit** | `Blackboex.Audit` | AuditLog | `AuditQueries` |
| **Policy** | `Blackboex.Policy` | — | — |
| **Telemetry** | `Blackboex.Telemetry` | — | — |

## Facade Pattern (defdelegate)

All contexts use `defdelegate` in the facade to delegate to sub-modules. External callers NEVER call sub-modules directly.

```elixir
# In Blackboex.Apis (facade):
defdelegate list_files(api), to: Blackboex.Apis.Files
defdelegate create_file(api, attrs), to: Blackboex.Apis.Files
defdelegate create_version(api, attrs), to: Blackboex.Apis.Versions
```

## Public APIs (Key Functions)

### Accounts
- `register_user/2` — creates user + personal org + membership atomically
- `get_user_by_email/1`, `get_user_by_email_and_password/2`, `get_user_by_session_token/1`
- `generate_user_session_token/1`, `delete_user_session_token/1`
- `login_user_by_magic_link/1`, `get_user_by_magic_link_token/1`
- `sudo_mode?/2` — checks if authentication is recent enough
- `update_user_preference(user, path, value) :: {:ok, User.t()} | {:error, Ecto.Changeset.t() | :forbidden}` — writes a leaf value in the `preferences` JSONB blob at the given string-key path; first segment must be in `@preferences_allowed_roots` or returns `{:error, :forbidden}`
- `get_user_preference(user, path, default) :: term()` — reads a value from `preferences` at the given string-key path; returns `default` when any segment is missing

### Organizations
- `create_organization/2` :: `(User.t(), map()) -> {:ok, %{organization, membership}} | {:error, ...}`
- `list_user_organizations/1`, `get_organization/1`
- `add_member/3`, `get_user_membership/2`
- `invite_member/3`, `accept_invitation/2` — invitation-based onboarding for new/existing users
- New organizations receive one managed sample project named `"Examples"` via `Blackboex.Samples`.

### Settings
- `setup_completed?/0` — cached singleton check used by `RequireSetup` plug
- `mark_setup_completed!/0`, `invalidate_cache/0`

### Onboarding
- `complete_first_run/1` — atomic first-run wizard transaction (admin user + org + project + instance settings)

### Apis
- `create_api/1`, `list_for_project/1`, `get_api/2`, `update_api/2`, `delete_api/1`
- `publish/2`, `unpublish/1` — lifecycle transitions
- `create_version/2`, `rollback_to_version/3`, `list_versions/1`
- `list_files/1`, `create_file/2`, `update_file_content/3`, `upsert_files/3`

### ArtifactProposals
- `create_proposal/2`, `get_proposal/2`, `get_proposal_by_run/2`, `list_pending_proposals/1`
- `update_proposal_payload/4` — edit the pending draft without changing the live artifact
- `accept_proposal/3`, `reject_proposal/3` — single review/apply flow for api/flow/page/playground agent output

### Samples
- `Blackboex.Samples.Manifest` is the single source of truth for platform samples/templates.
- API/Flow template facades read from the manifest. Do not add parallel sample lists in seeds, UI, or contexts.
- Managed sample records carry `sample_uuid`; sync updates by this stable identity.
- The sample pages are the guide of the product. A new feature needs a page and an example that works: see `samples/AGENTS.md`.

### Agent
- `Agent.start_edit/3` — `(Api.t(), scope, instruction)`, validates scope/message and enqueues the unified API change agent
- `Agent.start_plan/3` — drafts a reviewable plan first, without touching the API
- `FlowAgent.start/3`, `PageAgent.start/3`, `PlaygroundAgent.start/3` — same contract for the other artifacts

### AgentConversations
- Conversations: `get_or_create_active_conversation/1`, `start_new_conversation/1`, `archive_active_conversation/1`
- Runs: `create_run/1`, `mark_run_running/1`, `complete_run/2`, `fail_run/2`, `cancel_run/1`, `touch_run/1`, `list_stale_runs/1`, `get_active_run/2`
- Events: `append_event/2` — assigns the sequence under a run row lock
- Everything is addressed by a `subject` (`:api`, `:flow`, `:page` or `:playground`). See `agent_conversations/AGENTS.md`

### Plans
- `get_plan!/1`
- `create_draft_plan/3` — atomic insert of artifact-scoped `Plan` + ordered review-step `PlanTask` rows in `:draft`
- `attach_run/2`, `discard_plan/1`
- `approve_plan/3` — transitions `:draft → :approved`, persists reviewed markdown, and translates active-plan unique violations as `{:error, :concurrent_active_plan}`
- State machine: `mark_plan_running/1`, `mark_plan_done/1`, `mark_plan_failed/2`
- Plans are only for `:api`, `:flow`, `:page`, and `:playground`; there is no project-level subject.

### Audit
- `record/3` — at the end of a pipe: `flow |> Repo.delete() |> Audit.record("flow.deleted")`
- `track/1` — who works in this process
- `list/3`, `counts/2`, `export_csv/4` — the activity of an organization

### CodeGen
- `compile/2` :: `(Api.t(), String.t()) -> {:ok, module()} | {:error, ...}`
- `unload/1`, `loaded_module/1`, `module_name_for/1`
- `compile_files/2`, `lint/1`, `auto_format/1`
- `execute_plug/3` — runs a compiled module in the sandbox and sends its response from the calling process
- `extract_schema_attrs/1` — facade helper used after runtime compilation to derive `param_schema`, `example_request`, and `example_response`

## GenServers & Supervision

| GenServer | Purpose | Registry |
|-----------|---------|----------|
| `Agents.Session` | One per active run; runs `Agents.ChainRunner` in a Task | `Agents.SessionRegistry`, by run_id |
| `LLM.CircuitBreaker` | Health tracking per LLM integration | Keyed by `{project_id, integration_id}` |
| `Apis.Registry` | Tracks deployed compiled modules | Singleton |

## Oban Workers

| Worker | Queue | Schedule | Purpose |
|--------|-------|----------|---------|
| `Agents.KickoffWorker` | agents (10) | On-demand + each minute | Start a unified agent run (api/flow/page/playground), end the runs that a crash interrupted |
| `Apis.MetricRollupWorker` | analytics (5) | Hourly | Rollup API metrics |
| `Workers.HistoryWorker` | analytics (5) | Hourly | Delete the history older than each project keeps, unused files, old activity, and logins and invitations that expired |
| `Workers.QualityWorker` | quality (3) | On-demand | Try a case of quality of a flow |
| `Workers.FlowExecutionWorker` | flows (5) | On-demand + each minute | Run a flow, end a wait that timed out, continue the flows a deploy interrupted, start the scheduled ones |

## Invariants

1. **Scope always present** — every operation receives `%Scope{user, organization, membership}`
2. **Advisory locks on create_api** — `pg_advisory_xact_lock` prevents race conditions
3. **Conversations are event-sourced** — append-only Events with sequence numbers assigned by conversation facades under run-level locks; callers should not pre-reserve sequence numbers
4. **Review before apply** — agent output changes an artifact only through `ArtifactProposals.accept_proposal/3`
5. **CircuitBreaker protects LLM calls** — per LLM integration: 5 failures in 60s opens circuit, 30s recovery
6. **SecurityConfig is single source** — `LLM.SecurityConfig` owns generated API allowed/prohibited module lists; playground allowlisting is separate and explicitly documented
7. **Tenant scoping via `Blackboex.Tenancy`** — `*Queries` modules compose `Tenancy.scope_org/2` / `scope_project/2` (accept a `%Scope{}` or raw id) instead of open-coding `where(... organization_id == ^id ...)`. A `%Scope{}` missing the tenant raises `ArgumentError` rather than returning every row. `ApiQueries`/`FlowQueries` are the reference adopters; migrate other `*Queries` to it over time.

## Test Infrastructure

See root `AGENTS.md § Test Patterns` for the full reference.

**Key rules:**
- `DataCase` auto-imports ALL fixtures + `Mox.verify_on_exit!` — no manual imports needed
- Every schema insert MUST use a fixture function — never inline `%Schema{} |> changeset |> Repo.insert`
- New schema = new fixture function (create BEFORE writing tests)
- Mox for the LLM client — use `setup :stub_llm_client` for defaults
- Oban manual mode — `Oban.Testing.assert_enqueued/2`
