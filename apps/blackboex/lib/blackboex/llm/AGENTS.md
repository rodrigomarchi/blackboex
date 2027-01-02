# AGENTS.md — LLM Context

AI model interface layer. Facade: `Blackboex.LLM` (`llm.ex`).

## Request Flow

```
1. LLM.stream_text/2, generate_object/3 or embed/2
2. LLM.Operation checks project/org metadata and resolves the integration through Config
3. Spending.check/1, then CircuitBreaker.allow?({project_id, integration_id})
4. A row of llm_usage, with the error "interrupted": a crash does not hide the call
5. The call, which ends after 180 s of silence, or 10 minutes for an object. It repeats at most 5 times, and only what can work in some seconds
6. The answer must have its end: cut by tokens, by the connection or by a filter is an error
7. The row gets the tokens, the cost and the name of the error. `:on_usage` gets the same numbers
8. Only a failure of the provider counts for the circuit. Telemetry with `Events.emit_llm_call/1`
```

### Failures

`LLM.Failure` turns every error of ReqLLM, of the connection or of a client into one `t/0`. It is the
only place that reads them: ReqLLM hides a 401 of a stream in the `cause` of another error.

| Function | Use |
|----------|-----|
| `from/1` | The failure of any error |
| `message/1` (`LLM.error_message/1` from outside) | The sentence for a person. Also for a limit of spending, an open circuit and no integration |
| `no_answer?/1` (also in `LLM`) | The text of an error says that the AI did not answer. The flow is not wrong, so the editor does not offer **Fix with AI** |
| `repeat?/1` | Busy or down. Never a timeout or a connection that closed: the provider can charge both |
| `provider?/1` | Counts for the circuit. Not a wrong key or a refused request |
| `retry_after/1`, `name/1`, `detail/1` | The wait that the provider asks, the name in `llm_usage`, the text for the log |

**Only `Operation` repeats a call.** It gives `max_retries: 0` to ReqLLM (to embed, inside `req_http_options`), and uses the number of the
integration, or 5. Nothing repeats after a person saw part of the answer. Do not add another loop above
it: the numbers multiply.

A call that failed has an `error` in `llm_usage`. When the provider did not say the tokens, its cost is
unknown and stays 0: never invent one. The spending screen counts the ones that can have a cost.

### Integrations (several per project, one active)

There is **no platform key and no default model**. A project adds integrations in *LLM
Integrations*, and the active one serves every AI feature. The same provider can be in
several, with other models or options.

| Module | Role |
|--------|------|
| `Providers` | Catalog from ReqLLM: `list/0`, `get/1`, `models/1`, `model_choices/1` (with context and prices), `request_options/1`, `parse_headers/1`, `max_tokens/2`, `reads_pdf?/1`, `object_options/2` |
| `ProviderOptions` | Every option that ReqLLM accepts for a provider: `list/1` describes the inputs, `cast/2` turns the typed text into values, `excluded/0` has the ones left out |
| `Integrations` | `list/1` (no secrets), `get/2`, `get_active/1`, `configured?/1`, `create/2`, `update/2`, `activate/1`, `delete/1` |
| `Integrations.Integration` | Schema `llm_integrations`. `credentials` is an encrypted map, `options` keeps the typed text |

`opts` has `:integration_id`, `:provider`, `:model` (`"provider:id"`), the credentials and
the options of the integration. `:model_spec` comes with it when the integration changes the
limits or prices of the model, or when the catalog does not say that a gateway model streams.
Callers pass `project_id`, never a model.

**A new provider or option needs no code**: it comes with an update of ReqLLM. Add to
`@fields` in `Providers` only when a provider needs more than an API key.

**Extra headers** go in `req_http_options`. ReqLLM ignores them when it streams from the
providers in `@headers_by_hook`, which also get `on_finch_request`. Other providers can refuse
that option. `every_provider_test.exs` checks the headers of all of them.

**Never call ReqLLM without explicit credentials.** It would read the environment of the
server and send those keys to the base URL of a project. `providers_test.exs` checks it for
every provider. A Google service account is parsed, because ReqLLM reads text as a file path.

**Tests** replay the recordings of ReqLLM: see `test/support/req_llm_fixtures/README.md`.

In tests, `Blackboex.LLM.ClientMock` needs no integration.

## LLM Facade (`llm.ex`)

The facade now exposes circuit breaker operations directly:

```elixir
LLM.stream_text(prompt, opts)               # a text, with each piece to `:token_callback`. Also with messages and tools
LLM.generate_object(messages, schema, opts) # guarded structured call + usage persistence
LLM.embed(texts, opts)                      # the meaning of texts; `:model` and `:integration_id` are required
LLM.record_usage(attrs)                    # persists LLM.Usage record
LLM.spending_report(project_ids, month)    # what a month cost, by day, flow, chat, operation and model
LLM.spending_status(project | flow)        # nil without a limit, or %{spent, limit, percent, level}
LLM.spending_warnings(project, flow \\ nil) # the limits that are close (80%) or reached
LLM.format_cost(micros) / cost_to_dollars(micros) # "$1.23" to read, "1.23" for a field
LLM.list_providers() / get_provider(id) / list_models(provider)
LLM.list_integrations(project_id) / get_integration(project_id, id)
LLM.configured?(project_id)               # the project has an active integration
LLM.create_integration(project, attrs) / update_integration(i, attrs)
LLM.activate_integration(i) / delete_integration(i)
LLM.test_integration(integration, user_id) # [text:, tools:, fields:], each :ok | {:error, reason}
LLM.error_message(reason)                  # what a person reads
LLM.reads_pdf?(project_id)                 # the catalog says that its model reads PDF files
LLM.available?(project_id)                 # the circuit of the project provider is not open
LLM.allow?({project_id, integration_id}) / record_success/1 / record_failure/1
LLM.allowed_modules()                     # delegates to SecurityConfig
LLM.prohibited_modules()                  # delegates to SecurityConfig
```

`stream_text/2` takes a text, or a list of `ReqLLM` messages to continue a conversation, and
`:tools`. The result also has `:message` and `:finish_reason`. To keep a message in the database,
use the Ecto type `LLM.StoredMessage`: JSON would lose the signatures of the provider.

All production LLM calls should go through
`LLM.stream_text/2`, `LLM.generate_object/3` or `LLM.embed/2`. Direct provider-client calls
belong only inside `LLM.Operation` / provider adapters such as `ReqLLMClient`.

## Limits of spending

`Operation` calls `Spending.check/1` before the circuit, so a refused call is not a failure of the
provider. It reads the limits of now, and adds up the month only when there is one. The call that
passes the limit ends: nobody knows its cost before. A new caller gives `:flow_id` and
`:interface_id` when a step of a flow asks (they are in the context of a node), and shows the
message of `SpendingLimitError`.

## SecurityConfig — Single Source of Truth

`Blackboex.LLM.SecurityConfig` owns the policy for user code. It is an allowlist: `prohibited_modules/0` only names common mistakes for the prompts.

```elixir
SecurityConfig.allowed_modules() :: [String.t()]
SecurityConfig.prohibited_modules() :: [String.t()]
SecurityConfig.exception_modules() :: [String.t()]
SecurityConfig.allowed_erlang_functions() :: %{module() => :all | [atom()]}
SecurityConfig.blocked_functions() :: %{String.t() => [atom()]}   # inside allowed modules
```

**Rule:** Never duplicate these lists. `AstValidator` and `PromptFragments` read from `SecurityConfig`.

## Key Modules

| Module | Purpose |
|--------|---------|
| `SecurityConfig` | Single source for allowed/prohibited module lists |
| `Operation` | Guarded LLM execution path for text, streaming, and structured calls: limits of spending, circuit/rate checks, provider call, usage/cost persistence, canonical LLM telemetry |
| `CircuitBreaker` | GenServer. Health per integration: closed/open/half_open |
| `Failure` | Why a call did not work. See *Failures* |
| `PromptSanitizer` | `sanitize/2` for text that the model only reads: cuts it and puts a zero-width space before its fences. `block/3` for what the model must give back: whole and exact, in a fence longer than the ones inside. `check_size/1` refuses more than 200,000 characters before any call. `restore/1` takes the zero-width space out of an answer |
| `Block` | `extract/2`, `code/1` and `json/1`: the fenced block of an answer, also when it has fences inside. Code ends where it parses |
| `Edits` | `read/1`, `apply/2`: the SEARCH/REPLACE edits of an answer. Each SEARCH must be in only one place, and the problem is a sentence for the model |
| `Integrations.Trial` | The button **Test**: a text, a tool and an answer with fields |
| `PromptFragments.instruction_hierarchy/0` + `untrusted_data_wrapper/2` | Prompt-injection boundary. `instruction_hierarchy/0` is a stable system-prompt stanza (system policy > task > tool obs > embedded data); `untrusted_data_wrapper/2` wraps an already-sanitized span in `⟦UNTRUSTED …⟧ … ⟦END UNTRUSTED⟧` markers and strips forged markers. Layer ON TOP of `PromptSanitizer`, not instead of it. |
| `PromptFragments` | Canonical source for shared prompt text fragments (handler rules, modules, syntax, schemas) |
| `Spending` + `SpendingQueries` | The monthly limits of a project and of a flow (`check/1`, before each call), and the report of a month |
| `SpendingLimitError` | Why a call did not start. Its `message` is for people: show it, do not write another one |
| `Cost` | Money, always in millionths of a dollar (`cost_micros`). It is also the Ecto type of a limit: it reads the dollars that a person writes |
| `Usage` | Schema for `llm_usage` table. `user_id` is empty when nobody asked for the call, and when the person left: what was spent stays. `flow_id` and `interface_id` say which flow, and which chat or form, asked |

## Prompt-cache discipline (stable system prefix / volatile user message)

There is **no `PromptCache` module** and no `cache_control` construction in this
codebase today (an earlier doc described one that was never built — do not
reintroduce the reference without the module). The discipline is structural:

1. **Stable system, volatile user.** Generation builders pass a STABLE system
   prompt (role + fragments + template) to `LLM.stream_text` via
   the `:system` opt, and put VOLATILE content (user description, manifest,
   current files, history, error logs) in the user `prompt`. Builders that
   would bake volatile data into the system prefix are a regression — e.g. each
   file of an API uses `Agent.Prompts.build_system/1` (system) +
   `Agent.Prompts.build/2` (user).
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
`record_success/failure` after guarded LLM calls. Only `Failure.provider?/1` counts: a timeout, a
connection that ends, HTTP 5xx and 429.

## Limits

Blackboex does not cap generations: each project uses its own provider key, and the
provider enforces its limits. `Agent.CodePipeline` has at most 6 answers of code in a run of the
API agent, and the timeout of each adapter bounds the time.

## Model Routing

The active integration gives the model. `Providers.max_tokens/2` limits the output to what
the catalog says, and leaves it to the provider when the catalog does not know the model.

`LLM.Operation` extracts token counts from provider usage metadata and
persists `cost_micros` when the provider returns `cost_micros`,
`total_cost_micros`, `total_cost`, or `cost`.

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

1. **Never call `ReqLLMClient` directly** — use `LLM.stream_text/2` or `LLM.generate_object/3` for new production paths.
2. **`Prompts` no longer owns module lists** — `SecurityConfig` does. Check before adding to Prompts.
3. **Generated-code module atoms are policy too** — keep `Function` and dangerous Erlang aliases in `SecurityConfig.prohibited_modules/0`; `ASTValidator` blocks quoted module atoms such as `:"Elixir.System"` before dynamic dispatch can use them.
4. **Two ways to put text in a prompt** — what the model only reads (messages, history, errors) goes through `PromptSanitizer.sanitize/2`. What it must give back goes through `check_size/1` and `block/3`, and is never cut: the end would be lost when a person accepts.
5. **`usage` map may be empty** — always use `Map.get(usage, :input_tokens, 0)` with defaults.
6. **A limit needs a price** — a call of a model without a known price costs 0, and no limit stops it. `Providers` turns the prices of an integration into the components that ReqLLM reads: `cost` alone gives no cost.
7. **Recovery timeout is lazy** — circuit stays open until next `allow?` call after 30s.
8. **ReqLLM does not know every finish reason** — it gives `:error` for the `"tool_call"` of DeepSeek in Azure, and loses the reason in streams of the OpenAI models of Bedrock. `Operation.ended/2` has both cases. `ProviderReplayTest` finds them with the recorded answers, so run it after an update of ReqLLM.
9. **Streams wait for silence, not for the whole answer** — `:stream_idle_timeout` ends a stream that says nothing, before the connection does. Every text is a stream, also when nobody sees it: there is no other way to ask for one.
10. **The newest Claude models refuse a tool that they must call** (HTTP 400). `Providers.object_options/2` asks for an object as the format of the answer. A new call must not set `tool_choice`. In Azure, ReqLLM has no other way for Claude, so objects do not work there with these models. DeepSeek does not have to call a tool while it thinks, so `object_options/2` turns the thinking off for objects.
11. **A schema must close every object** with `additionalProperties: false`. ReqLLM closes only the first one for Anthropic. `JsonSchema.from_fields/1` closes all.
12. **A model newer than the catalog has no price and gets old options** — `mix deps.update req_llm llm_db` brings it. Always both.
13. **A price can depend on the region, the speed or the hour** — when the answer does not say them, ReqLLM gives no cost. `Operation` then uses the usual price of the catalog (`Cost.from_tokens/2`): a cost of 0 would hide from the limits.
14. **The examples of the prompts are code that the model copies** — `PromptExamplesTest` compiles and runs each one. Add a new example there.
