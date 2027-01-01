# AGENTS.md — Testing Context

API test framework. Facade: `Blackboex.Testing` (`testing.ex`).

## Query Module

`TestingQueries` — all `Ecto.Query` composition for test suites and test requests. Sub-modules call `TestingQueries`, not inline queries.

## Two Responsibilities

1. **LLM-generated unit tests** — `TestGenerator` asks LLM to write ExUnit tests for an API's handler. Stored as `TestSuite`, executed in `TestRunner` sandbox.
2. **HTTP request history** — `TestRequest` records manual test requests from the UI (method, path, headers, body, response).

## Key Modules

| Module | Purpose |
|--------|---------|
| `Testing` | Facade: the requests of the Run tab, and what is hidden in them |
| `TestingQueries` | Query builders of the requests |
| `TestGenerator` | `generate(api, opts)` → `{:ok, code}` or `{:error, sentence}`. The tests must compile and run with the code; when they do not, the model corrects them, at most 3 times. `opts` go whole to `LLM.stream_text/2` |
| `TestRunner` | Executes tests in isolated sandbox (30s timeout, 20MB heap) |
| `TestRequest` | Schema: `test_requests`. One per manual HTTP request from UI. |
| `TestPrompts` | `system_prompt/0`, `build_generation_prompt/3` (with the tests of now, to keep them), `build_retry_prompt/3` |
| `SandboxCase` | Replaces `use ExUnit.Case` in generated tests (prevents ExUnit registration) |
| `ResponseValidator` | Checks manual test responses: 2xx status and JSON body |
| `ContractValidator` | Full OpenAPI contract validation via ExJsonSchema |
| `RequestExecutor` | HTTP execution with SSRF protection (relative paths only) |
| `SampleData` | Generates test payloads from API schema (no LLM) |
| `SnippetGenerator` | Code snippets in 6 languages (curl, python, js, elixir, ruby, go) |

## Sandbox Constraints

| Limit | Default | Hard Cap |
|-------|---------|----------|
| Timeout | 30s | 60s |
| Heap size | 20MB | 50MB |

## Public API (Facade)

```elixir
# TestRequest
create_test_request(map()) :: {:ok, TestRequest.t()} | {:error, Ecto.Changeset.t()}
list_test_requests(api_id, limit) :: [TestRequest.t()]
clear_history(api_id) :: {:ok, non_neg_integer()}
```

`create_test_request/1` auto-applies: header redaction (authorization, cookie, x-api-key, etc.) + response body truncation at 65,536 bytes.

## Gotchas

1. **Give all the options of the integration** to `TestGenerator`: without the prices a call costs 0, and no limit stops it.
1. **Generated test validation is compile-focused** — TestGenerator parses generated ExUnit, rejects bare calls to handler functions such as `handle(...)`, rejects direct calls to private handler helpers, and uses `TestRunner` to ensure tests compile with the handler loaded as `Handler`. Assertion failures are accepted here and handled later by the API pipeline's run/fix loop.
1. **The same code as the API** — `TestRunner` and `Compiler` build the module with `CodeGen.SourceFiles`, so code cannot compile in one and fail in the other. Each run has names of its own (`Handler_N`), and the tests run in `Handler_N.Suite`, where `Handler` and the modules of the helper files are aliases. Runs at the same time never meet.
2. **Empty test module** — `TestRunner` errors if no module has tests. LLM may generate arity-2 tests that SandboxCase doesn't define.
3. **An error to compile the code is an answer, not a log** — it goes to the model, or to the Validation tab, with its reason.
4. **`ContractValidator` requires decoded body** — body must be a map, not binary. Use `ResponseValidator` for binary bodies.
5. **`RequestExecutor` SSRF guard** — only allows relative paths `^/api/[^/]+/[^/]+`. Any URL with scheme or host is rejected.
