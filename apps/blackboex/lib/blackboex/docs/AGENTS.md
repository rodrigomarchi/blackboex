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
Docs.generate_openapi(api, opts \\ []) :: map()
```

Options for `generate/2`: `:source_code`, and the ones of `LLM.stream_text/2` as they are. Give all the
options of the integration: without its prices a call costs 0, and no limit stops it.

## DocGenerator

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

- `Agent.Pipeline.Generation.write_docs/2` → `DocGenerator.generate/2`
- `Testing.TestGenerator` → `OpenApiGenerator.generate/2` (for test prompt context)

## Gotchas

1. **Use the wrapper** — DocGenerator LLM calls must stay on `Blackboex.LLM.stream_text/2` so circuit breaker recording, rate limits, and `llm_usage` rows remain consistent.
2. **Stub Api in pipeline** — generates with `name: "API"`, `method: "POST"`, `requires_auth: true`. OpenAPI spec is for LLM context only.
3. **Mock LLM, not DocGenerator** — use `Blackboex.LLM.ClientMock` in tests. `DocGeneratorTest` uses `async: false` (global mock).
