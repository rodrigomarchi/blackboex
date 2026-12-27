# AGENTS.md — LLM Context

AI model interface layer. Facade: `Blackboex.LLM` (`llm.ex`).

## Request Flow

```
1. LLM.generate_text/2 or LLM.generate_object/3
2. LLM.Operation validates project/user/org metadata
3. LLM.Operation checks CircuitBreaker.allow?(provider)
4. LLM.Operation resolves the project API key through Config
5. LLM.Operation calls the provider/client
6. on success: record_success(provider) + record_usage(attrs)
   on failure: record_failure(provider)
7. LLM.Operation emits `Events.emit_llm_call/1` for the normalized call metrics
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

The facade now exposes circuit breaker operations directly:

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

`Blackboex.LLM.SecurityConfig` owns the policy for user code. It is an allowlist: `prohibited_modules/0` only names common mistakes for the prompts.

```elixir
SecurityConfig.allowed_modules() :: [String.t()]
SecurityConfig.prohibited_modules() :: [String.t()]
SecurityConfig.exception_modules() :: [String.t()]
SecurityConfig.allowed_erlang_functions() :: %{module() => :all | [atom()]}
SecurityConfig.blocked_functions() :: %{String.t() => [atom()]}   # inside allowed modules
```

**Rule:** Never duplicate these lists. `AstValidator` reads from `SecurityConfig`. `Prompts` reads from `SecurityConfig`. Do NOT define `allowed_modules/0` or `prohibited_modules/0` in `Prompts` or anywhere else.

## Key Modules

| Module | Purpose |
|--------|---------|
| `SecurityConfig` | Single source for allowed/prohibited module lists |
| `Config` | `client/0` — resolves mock in test, `ReqLLMClient` in prod |
| `Operation` | Guarded LLM execution path for text, streaming, and structured calls: circuit/rate checks, provider call, usage/cost persistence, canonical LLM telemetry |
| `CircuitBreaker` | GenServer. Per-provider health: closed/open/half_open |
| `PromptSanitizer` | Shared prompt-boundary sanitizer. Caps untrusted text and neutralizes line-start backtick/tilde fences with a zero-width prefix before interpolation. |
| `PromptFragments.instruction_hierarchy/0` + `untrusted_data_wrapper/2` | Prompt-injection boundary. `instruction_hierarchy/0` is a stable system-prompt stanza (system policy > task > tool obs > embedded data); `untrusted_data_wrapper/2` wraps an already-sanitized span in `⟦UNTRUSTED …⟧ … ⟦END UNTRUSTED⟧` markers and strips forged markers. Layer ON TOP of `PromptSanitizer`, not instead of it. |
| `PromptFragments` | Canonical source for shared prompt text fragments (handler rules, code quality, etc.) |
| `PromptParsers` | Response parsing (code blocks, SEARCH/REPLACE, sanitization) |
| `Prompts` | System prompts and generation prompt builders (composes from PromptFragments) |
| `EditPrompts` | SEARCH/REPLACE diff format for conversational editing |
| `StreamHandler` | Fire-and-forget streaming task backed by `LLM.stream_text/2` |
| `Usage` | Schema for `llm_usage` table |

## Prompt-cache discipline (stable system prefix / volatile user message)

There is **no `PromptCache` module** and no `cache_control` construction in this
codebase today (an earlier doc described one that was never built — do not
reintroduce the reference without the module). The discipline is structural:

1. **Stable system, volatile user.** Generation builders pass a STABLE system
   prompt (role + fragments + template) to `LLM.generate_text/stream_text` via
   the `:system` opt, and put VOLATILE content (user description, manifest,
   current files, history, error logs) in the user `prompt`. Builders that
   would bake volatile data into the system prefix are a regression — e.g. the
   multi-file handler uses `Prompts.generation_system_prompt/1` (system) +
   `Prompts.handler_generation_prompt/2` (user); helpers use
   `Prompts.helper_file_system_prompt/0` + `helper_file_user_message/4`.
   Locked by the `:cache` cases in `Blackboex.Eval`.
2. **Observability.** Cache hit-rate is measured via the `cache_read_tokens` /
   `cache_write_tokens` measurements on `[:blackboex, :llm, :call]` (see Model
   Routing below). Persistent zero reads on a long-prefix family signal that a
   volatile value has crept into the system prefix.

Actually adding Anthropic `cache_control` breakpoints (to realize cache savings)
is a separate provider-integration task and is NOT yet wired.

## CircuitBreaker States

```
closed ──[5 failures in 60s]──► open ──[30s]──► half_open ──[2 successes]──► closed
```

`LLM.Operation` is responsible for `allow?` before and
`record_success/failure` after guarded LLM calls.

## Limits

Blackboex does not cap generations: each project uses its own provider key, and the
provider enforces its limits. `Agent.Pipeline.Budget` still bounds the tokens, cost and
time of a single run.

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

The `[:blackboex, :llm, :call]` measurements include `cache_read_tokens` and
`cache_write_tokens` (prompt-cache observability — Operation reads Anthropic's
`cache_read_input_tokens`/`cache_creation_input_tokens` and aliases under
`cache_tokens/1`). Persistent zero `cache_read_tokens` on a long-prefix family
signals cache-prefix fragmentation. These are telemetry-only (not persisted to
`llm_usage`).

## Gotchas

1. **Never call `ReqLLMClient` directly** — use `LLM.generate_text/2` or `LLM.generate_object/3` for new production paths.
2. **`Prompts` no longer owns module lists** — `SecurityConfig` does. Check before adding to Prompts.
3. **Generated-code module atoms are policy too** — keep `Function` and dangerous Erlang aliases in `SecurityConfig.prohibited_modules/0`; `ASTValidator` blocks quoted module atoms such as `:"Elixir.System"` before dynamic dispatch can use them.
4. **Use `PromptSanitizer` for untrusted prompt text** — current artifact content, user messages, history, error text, and continuation summaries must be capped and fence-neutralized before interpolation.
5. **`usage` map may be empty** — always use `Map.get(usage, :input_tokens, 0)` with defaults.
6. **`StreamHandler` task is detached** — always set a `Process.send_after/3` timeout in LiveView.
7. **Recovery timeout is lazy** — circuit stays open until next `allow?` call after 30s.
