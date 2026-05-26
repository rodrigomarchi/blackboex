# AGENTS.md — LLM Context

AI model interface layer. Facade: `Blackboex.LLM` (`llm.ex`).

## Request Flow

```
1. LLM.generate_text/2 or LLM.generate_object/3
2. LLM.Operation validates project/user/org metadata
3. LLM.Operation checks CircuitBreaker.allow?(provider)
4. LLM.Operation checks RateLimiter.check_rate(user_id, plan)
5. LLM.Operation resolves the project API key through Config
6. LLM.Operation calls the provider/client
7. on success: record_success(provider) + record_usage(attrs)
   on failure: record_failure(provider)
8. LLM.Operation emits `Events.emit_llm_call/1` for the normalized call metrics
```

### Per-project API key

There is **no platform Anthropic key**. Every caller must thread `project_id`
down to `LLM.Config.client_for_project/1`, which resolves:

- `{:ok, client, [api_key: plaintext]}` when the project has an Anthropic key
  configured via `ProjectEnvVars.put_llm_key/4`
- `{:error, :not_configured}` when the project has no key — callers surface
  this to the UI via the `llm_not_configured_banner` component

In test env, when `client()` resolves to `Blackboex.LLM.ClientMock` and no
key is configured, a dummy key is returned. Production always enforces
`:not_configured`.

### Legacy `Config.client/0`

The old `Config.client/0` is still exported (returns the resolved client
module), but callers **must** use `client_for_project/1` to obtain the
api_key opts. Never call `ReqLLMClient` directly — the client would have no
key to use.

## LLM Facade (`llm.ex`)

The facade now exposes circuit breaker and rate limiter operations directly:

```elixir
LLM.generate_text(prompt, opts)             # guarded text call + usage persistence
LLM.stream_text(prompt, opts)               # guarded streaming call + usage persistence
LLM.generate_object(messages, schema, opts) # guarded structured call + usage persistence
LLM.record_usage(attrs)                    # persists LLM.Usage record
LLM.allow?(provider)                       # CircuitBreaker.allow?/1
LLM.record_success(provider)              # CircuitBreaker.record_success/1
LLM.record_failure(provider)              # CircuitBreaker.record_failure/1
LLM.allowed_modules()                     # delegates to SecurityConfig
LLM.prohibited_modules()                  # delegates to SecurityConfig
```

All production LLM calls should go through `LLM.generate_text/2`,
`LLM.stream_text/2`, or `LLM.generate_object/3`. Direct provider-client calls
belong only inside `LLM.Operation` / provider adapters such as `ReqLLMClient`.

## SecurityConfig — Single Source of Truth

`Blackboex.LLM.SecurityConfig` owns the allowed/prohibited module lists.

```elixir
SecurityConfig.allowed_modules() :: [String.t()]
SecurityConfig.prohibited_modules() :: [String.t()]
```

**Rule:** Never duplicate these lists. `AstValidator` reads from `SecurityConfig`. `Prompts` reads from `SecurityConfig`. Do NOT define `allowed_modules/0` or `prohibited_modules/0` in `Prompts` or anywhere else.

## Key Modules

| Module | Purpose |
|--------|---------|
| `SecurityConfig` | Single source for allowed/prohibited module lists |
| `Config` | `client/0` — resolves mock in test, `ReqLLMClient` in prod |
| `Operation` | Guarded LLM execution path for text, streaming, and structured calls: circuit/rate checks, provider call, usage/cost persistence, canonical LLM telemetry |
| `CircuitBreaker` | GenServer. Per-provider health: closed/open/half_open |
| `RateLimiter` | Per-user token bucket (ExRated). `check_rate(user_id, plan)` |
| `PromptSanitizer` | Shared prompt-boundary sanitizer. Caps untrusted text and neutralizes line-start backtick/tilde fences with a zero-width prefix before interpolation. |
| `PromptFragments` | Canonical source for shared prompt text fragments (handler rules, code quality, etc.) |
| `PromptParsers` | Response parsing (code blocks, SEARCH/REPLACE, sanitization) |
| `Prompts` | System prompts and generation prompt builders (composes from PromptFragments) |
| `EditPrompts` | SEARCH/REPLACE diff format for conversational editing |
| `StreamHandler` | Fire-and-forget streaming task backed by `LLM.stream_text/2` |
| `Usage` | Schema for `llm_usage` table |
| `PromptCache` | Sole sanctioned constructor for Anthropic `cache_control` segments. `stable_segment/2` defaults to `ttl: "1h"`; `volatile_segment/1` is non-cached. Enforced by `Credo.Check.Custom.AnthropicCacheTtl` |

## Prompt cache discipline (Δ2 — M4)

All Project Agent LLM calls MUST construct `cache_control:` segments via
`Blackboex.LLM.PromptCache.stable_segment/2`. The custom Credo check
`Credo.Check.Custom.AnthropicCacheTtl` (registered in `.credo.exs` and
located at `apps/blackboex/lib/blackboex/credo_checks/anthropic_cache_ttl.ex`)
enforces two rules at every `make lint`:

1. **Outside the sanctioned scope** (anything not in
   `lib/blackboex/llm/prompt_cache.ex` or `lib/blackboex/project_agent/`):
   any literal `cache_control:` key in a map or keyword list is an issue.
2. **Inside the sanctioned scope**: every `cache_control:` map literal
   must include `ttl:` whose value is a literal binary string
   (`"5m"` or `"1h"`).

Rationale: Anthropic prompt cache silently defaults to the 5-minute TTL
when omitted, making cost projections unstable for orchestration
workloads. The 1-hour TTL pays back after a single reuse and must be
explicit at every call site.

## CircuitBreaker States

```
closed ──[5 failures in 60s]──► open ──[30s]──► half_open ──[2 successes]──► closed
```

`LLM.Operation` is responsible for `allow?` before and
`record_success/failure` after guarded LLM calls.

## Rate Limits

| Plan | Requests/hour |
|------|--------------|
| `:free` | 10 |
| `:pro` | 100 |
| `:enterprise` | 1_000 |

There is no per-tier counter in current code. The former `llm_usage.tier`
column was dropped; do not pass `tier:` or document per-tier behavior unless
the schema and `RateLimiter` are reintroduced together.

## Model Routing

`Blackboex.LLM.Config.client_for_project(project_id)` resolves only the
project-scoped API key. Callers can pass `:model` to `LLM.Operation`, which
is forwarded to text clients or used as the structured-call model.

`LLM.Operation` extracts token counts from provider usage metadata and
persists `cost_cents` when the provider returns `cost_cents`,
`total_cost_cents`, `total_cost`, or `cost`.

`LLM.Operation` is also the canonical source for
`[:blackboex, :llm, :call]` telemetry. Do not translate ReqLLM's lower-level
`[:req_llm, :token_usage]` event into the same Blackboex event; that double
counts wrapped provider calls.

## Gotchas

1. **Never call `ReqLLMClient` directly** — use `LLM.generate_text/2` or `LLM.generate_object/3` for new production paths.
2. **`Prompts` no longer owns module lists** — `SecurityConfig` does. Check before adding to Prompts.
3. **Generated-code module atoms are policy too** — keep `Function` and dangerous Erlang aliases in `SecurityConfig.prohibited_modules/0`; `ASTValidator` blocks quoted module atoms such as `:"Elixir.System"` before dynamic dispatch can use them.
4. **Use `PromptSanitizer` for untrusted prompt text** — current artifact content, user messages, history, error text, and continuation summaries must be capped and fence-neutralized before interpolation.
5. **`usage` map may be empty** — always use `Map.get(usage, :input_tokens, 0)` with defaults.
6. **`StreamHandler` task is detached** — always set a `Process.send_after/3` timeout in LiveView.
7. **Recovery timeout is lazy** — circuit stays open until next `allow?` call after 30s.
