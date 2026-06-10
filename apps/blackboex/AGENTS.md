# AGENTS.md — Domain App (blackboex)

Pure business logic. Zero Phoenix dependencies. All contexts accessed via facade modules.

Each context has its own AGENTS.md — **read it before generating code in that area.**

## Context Map

| Context | Facade | Key Schemas | Query Module |
|---------|--------|-------------|--------------|
| **Accounts** | `Blackboex.Accounts` | User, UserToken, Scope | `UserQueries` |
| **Organizations** | `Blackboex.Organizations` | Organization, Membership, Invitation | `OrganizationQueries` |
| **Settings** | `Blackboex.Settings` | InstanceSetting | — |
| **Onboarding** | `Blackboex.Onboarding` | — | — |
| **Apis** | `Blackboex.Apis` | Api, ApiKey, ApiVersion, ApiFile | `ApiQueries`, `FileQueries`, `VersionQueries` |
| **ArtifactProposals** | `Blackboex.ArtifactProposals` | ArtifactProposal | `ArtifactProposalQueries` |
| **Flows** | `Blackboex.Flows` | Flow | `FlowQueries` |
| **FlowExecutions** | `Blackboex.FlowExecutions` | FlowExecution, NodeExecution | `FlowExecutionQueries` |
| **ProjectEnvVars** | `Blackboex.ProjectEnvVars` | ProjectEnvVar | `ProjectEnvVarQueries` |
| **Projects** | `Blackboex.Projects` | Project, ProjectMembership | `ProjectQueries` |
| **Samples** | `Blackboex.Samples.Manifest` | — | — |
| **Plans** | `Blackboex.Plans` | Plan, PlanTask | `PlanQueries` |
| **AgentConversations** | `Blackboex.AgentConversations` | AgentConversation, AgentRun, AgentEvent | `AgentConversationQueries` | unified conversation/run/event model for api/flow/page/playground agents. See `agent_conversations/AGENTS.md` |
| **Agent** | `Blackboex.Agent` | — | — |
| **CodeGen** | `Blackboex.CodeGen` | — | — |
| **Billing** | `Blackboex.Billing` | Subscription, UsageEvent, DailyUsage | `BillingQueries` |
| **LLM** | `Blackboex.LLM` | Usage | `Operation`, `PromptSanitizer` |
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
- `register_user/1` — creates user + personal org + membership atomically
- `get_user_by_email/1`, `get_user_by_email_and_password/2`, `get_user_by_session_token/1`
- `generate_user_session_token/1`, `delete_user_session_token/1`
- `login_user_by_magic_link/1`, `get_user_by_magic_link_token/1`
- `sudo_mode?/2` — checks if authentication is recent enough
- `update_user_preference(user, path, value) :: {:ok, User.t()} | {:error, Ecto.Changeset.t() | :forbidden}` — writes a leaf value in the `preferences` JSONB blob at the given string-key path; first segment must be in `@preferences_allowed_roots` or returns `{:error, :forbidden}`
- `get_user_preference(user, path, default) :: term()` — reads a value from `preferences` at the given string-key path; returns `default` when any segment is missing

### Organizations
- `create_organization/2` :: `(User.t(), map()) -> {:ok, %{organization, membership}} | {:error, ...}`
- `list_user_organizations/1`, `get_organization!/1`, `get_organization/1`
- `add_member/3`, `get_user_membership/2`
- `invite_member/3`, `accept_invitation/2` — invitation-based onboarding for new/existing users
- New organizations receive one managed sample project named `"Examples"` via `Blackboex.Projects.Samples`.

### Settings
- `setup_completed?/0` — cached singleton check used by `RequireSetup` plug
- `mark_setup_completed!/1`, `get_settings/0`, `invalidate_cache/0`

### Onboarding
- `complete_first_run/1` — atomic first-run wizard transaction (admin user + org + project + instance settings)

### Apis
- `create_api/1`, `list_apis/1`, `get_api/2`, `update_api/2`, `delete_api/1`
- `publish/2`, `unpublish/1` — lifecycle transitions
- `create_version/2`, `rollback_to_version/3`, `list_versions/1`
- `list_files/1`, `create_file/2`, `update_file_content/3`, `upsert_files/3`
- **Removed from Apis:** `start_agent_generation/3`, `start_agent_edit/3` → now in `Agent` facade

### ArtifactProposals
- `create_proposal/2`, `get_proposal/2`, `get_proposal_by_run/2`, `list_pending_proposals/1`
- `update_proposal_payload/4` — edit the pending draft without changing the live artifact
- `accept_proposal/3`, `reject_proposal/3` — single review/apply flow for api/flow/page/playground agent output

### Samples
- `Blackboex.Samples.Manifest` is the single source of truth for platform samples/templates.
- API/Flow template facades read from the manifest. Do not add parallel sample lists in seeds, UI, or contexts.
- Managed sample records carry `sample_uuid`; sync updates by this stable identity.

### Agent
- `Agent.start_generation/3` — compatibility alias for the API change flow; enqueues the same `:edit` run as `start_edit/3`
- `Agent.start_edit/3` — `(Api.t(), scope, instruction)`, validates scope/message and enqueues the unified API change agent

### Conversations
- `get_or_create_conversation/3` — race-safe lazy API conversation creation
- `create_run/1`, `complete_run/2`
- `cancel_run/1` — marks API runs `"cancelled"` and appends a durable `status_change` cancellation event
- `touch_run/1`, `list_stale_runs/1`
- `append_event/1` — assigns event sequence under a run row lock and increments `Run.event_count` atomically
- `next_sequence/1` — informational compatibility helper, not a sequence reservation primitive

### Plans
- `list_plans_for_project/2`, `get_plan!/1`, `get_active_plan/1`, `list_tasks/1`, `get_task!/1`
- `list_plans_for_conversation/2`, `get_active_plan_for_conversation/1`
- `create_draft_plan/3` — atomic insert of artifact-scoped `Plan` + ordered review-step `PlanTask` rows in `:draft`
- `attach_run/2`, `discard_plan/1`
- `approve_plan/3` — transitions `:draft → :approved`, persists reviewed markdown, and translates active-plan unique violations as `{:error, :concurrent_active_plan}`
- State machine: `mark_plan_running/1`, `mark_plan_done/1`, `mark_plan_failed/2`
- Plans are only for `:api`, `:flow`, `:page`, and `:playground`; there is no project-level subject.

### Billing
- `get_subscription/1`, `create_or_update_subscription/1`
- `create_checkout_session/4`, `create_portal_session/2`
- `record_usage_event/1`, `get_daily_usage_for_period/3`

### Audit
- `log/2` — `(action_string, attrs_map)`
- `list_logs/2`, `list_recent_activity/2`
- `track/1` — ExAudit row-level tracking

### CodeGen
- `compile/2` :: `(Api.t(), String.t()) -> {:ok, module()} | {:error, ...}`
- `unload/1`, `module_name_for/1`
- `validate_and_test/3`, `validate_on_save/4`
- `extract_schema_attrs/1` — facade helper used after runtime compilation to derive `param_schema`, `example_request`, and `example_response`

## GenServers & Supervision

| GenServer | Purpose | Registry |
|-----------|---------|----------|
| `Agent.Session` | One per active run — thin shell, delegates to Session.* | Dynamic, named by run_id |
| `LLM.CircuitBreaker` | Per-provider health tracking | Named by provider atom |
| `Apis.Registry` | Tracks deployed compiled modules | Singleton |

## Oban Workers

| Worker | Queue | Schedule | Purpose |
|--------|-------|----------|---------|
| `Agents.KickoffWorker` | agents (1) | On-demand | Start a unified agent run (api/flow/page/playground) |
| `Billing.UsageAggregationWorker` | billing (10) | Daily | Aggregate usage events |
| `Apis.MetricRollupWorker` | analytics (5) | Hourly | Rollup API metrics |
| `Workers.FlowExecutionWorker` | flows (3) | On-demand | Run a flow execution asynchronously |

## Invariants

1. **Scope always present** — every operation receives `%Scope{user, organization, membership}`
2. **Advisory locks on create_api** — `pg_advisory_xact_lock` prevents race conditions
3. **Conversations are event-sourced** — append-only Events with sequence numbers assigned by conversation facades under run-level locks; callers should not pre-reserve sequence numbers
4. **Billing gates expensive operations** — `Enforcement.check/2` before create_api, llm_generation
5. **CircuitBreaker protects LLM calls** — 5 failures in 60s opens circuit, 30s recovery
6. **SecurityConfig is single source** — `LLM.SecurityConfig` owns generated API allowed/prohibited module lists; playground allowlisting is separate and explicitly documented
7. **Tenant scoping via `Blackboex.Tenancy`** — `*Queries` modules compose `Tenancy.scope_org/2` / `scope_project/2` (accept a `%Scope{}` or raw id) instead of open-coding `where(... organization_id == ^id ...)`. A `%Scope{}` missing the tenant raises `ArgumentError` rather than returning every row. `ApiQueries`/`FlowQueries` are the reference adopters; migrate other `*Queries` to it over time.

## Test Infrastructure

See root `AGENTS.md § Test Patterns` for the full reference.

**Key rules:**
- `DataCase` auto-imports ALL fixtures + `Mox.verify_on_exit!` — no manual imports needed
- Every schema insert MUST use a fixture function — never inline `%Schema{} |> changeset |> Repo.insert`
- New schema = new fixture function (create BEFORE writing tests)
- Mox for LLM/Stripe — use `setup :stub_llm_client` or `setup :stub_stripe` for defaults
- Oban manual mode — `Oban.Testing.assert_enqueued/2`
