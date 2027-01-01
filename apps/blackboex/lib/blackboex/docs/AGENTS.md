# AGENTS.md — Docs Context

Documentation generation for user-defined APIs. Facade: `Blackboex.Docs` (`docs.ex`).

## Modules

| Module | Purpose | File |
|--------|---------|------|
| `Docs` | Facade: `generate/2` | `docs.ex` |
| `DocGenerator` | LLM-driven Markdown docs | `doc_generator.ex` |
| `OpenApiGenerator` | Deterministic OpenAPI 3.1 map (no LLM) | `open_api_generator.ex` |
| `DocPrompts` | Prompt builders + sanitization | `doc_prompts.ex` |

**Previously:** No facade — callers aliased leaf modules directly. Now use `Blackboex.Docs` facade.

## Public API (Facade)

```elixir
Docs.generate(api, opts \\ []) :: {:ok, String.t()} | {:error, String.t()}   # the error is for the person
```

Options for `generate/2`: `:source_code`, and the ones of `LLM.stream_text/2` as they are. Give all the
options of the integration: without its prices a call costs 0, and no limit stops it.

## DocGenerator

`opening/1` is the first paragraph of the docs. It becomes the description of an API whose description is still the first
request (`Adapters.Api`): the public page and the OpenAPI show it. The prompt says that the description can be old, and that
values of a table are not for the docs.

- Always a stream, also without `:token_callback`, so that a long text has no limit of time while it arrives
- A model that puts the whole text in a fence is fine: the fence goes away, and the ones inside stay
- Soft failure in pipeline: `documentation_md: nil` if doc generation fails, does not abort

## OpenApiGenerator

Deterministic, no LLM. Returns plain `map()` (JSON-serializable).

| `template_type` | Paths |
|----------------|-------|
| `"computation"` | `GET /`, `POST /` |
| `"crud"` | `GET /`, `POST /`, `GET /{id}`, `PUT /{id}`, `DELETE /{id}` |
| `"webhook"` | `POST /` only |

`to_json(spec)` and `to_yaml(spec)` for serialization. Served by `ApiDocsPlug` at `/api/:org/:slug/openapi.json|yaml|docs`.

## Security

`DocPrompts` sanitizes user data before embedding in prompts:
- `source_code`: whole, in a fence longer than the ones inside (`PromptSanitizer.block/3`)
- name/description: backticks stripped, capped at 10,000 chars

## Integration Points

- `Agent.CodePipeline` → `DocGenerator.generate/2`, when all the examples pass

## Gotchas

1. **Use the wrapper** — DocGenerator LLM calls must stay on `Blackboex.LLM.stream_text/2` so circuit breaker recording, rate limits, and `llm_usage` rows remain consistent.
2. **The model says only what the code does.** The address, the keys and the limits are in other screens, and the examples
   come from the tests that passed (`Agent.Examples.to_markdown/1`). Do not ask the model for them: it invents.
3. **Mock LLM, not DocGenerator** — use `Blackboex.LLM.ClientMock` in tests. `DocGeneratorTest` uses `async: false` (global mock).
