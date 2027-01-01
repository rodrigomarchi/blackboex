# AGENTS.md — CodeGen Context

Compilation, validation, and security enforcement for user-generated API code.

Facade: `Blackboex.CodeGen` (`code_gen.ex`). All callers use the facade.

## Pipeline Overview

```
Source code
  ├─→ AstValidator — security checks (forbidden modules, dangerous fns, atom limit)
  ├─→ Compiler — wraps in namespace, Module.create/3, hot reload
  ├─→ Linter — Credo + auto-format
  └─→ SchemaExtractor — param/response JSON schema from @spec
```

## Key Modules

| Module | Purpose | File |
|--------|---------|------|
| `CodeGen` | Facade: `compile/2`, `compile_files/2`, `check_files/2`, `extract_schema_attrs/1`, sandbox/validation helpers | `code_gen.ex` |
| `Compiler` | `compile/2`, `compile_files/2`, `check_files/2` (whether it compiles, without loading it: use it for code that nobody accepted), `unload/1` (API, module or `nil`), `loaded_module/1`, `module_name_for/1` (a string: names do not become atoms until the code is accepted) | `compiler.ex` |
| `SourceFiles` | `build/2`: the files of an API become the text of one module. The compiler and the test runner both start here | `source_files.ex` |
| `UserCode` | `parse/1`, `compile/1`, `eval/3`: the only place that turns user text into code | `user_code.ex` |
| `AstValidator` | Security validation on parsed AST | `ast_validator.ex` |
| `AstHardener` | Rewrites `data.field` so that it only reads maps | `ast_hardener.ex` |
| `Linter` | Credo + auto-format | `linter.ex` |
| `DiffEngine` | `compute_diff/2`, `apply_search_replace/2`: exact, then line by line without the spaces at their end. Without a match, or with more than one, it is an error, never a guess | `diff_engine.ex` |
| `SchemaExtractor` | Extract param/response JSON schemas | `schema_extractor.ex` |
| `ModuleBuilder` | `build_module/3`: the Plug module around the code, by type of API | `module_builder.ex` |
| `Sandbox` | Runs modules in an isolated process with heap and time limits | `sandbox.ex` |
| `HandlerRuntime` | `env/1` and `validation_errors/1` (what is wrong in a changeset, as sentences) for API code, and removal of env values from error messages | `handler_runtime.ex` |
| `BufferedConnAdapter` | Holds the sandboxed response in memory; `Sandbox.execute_plug/3` sends it from the request process | `buffered_conn_adapter.ex` |

## Deterministic semantic checks (`SourceFiles.build/2`)

Beyond security, the compiler deterministically rejects two recurring LLM mistakes
*before* the LLM fix loop runs (they used to be prompt-text-only):

- **`elsif`** — Elixir has no `elsif`; flagged before the code is built.
- **Embedded `changeset/1`** — a nested schema referenced by `embeds_one`/`embeds_many`
  that defines `changeset/1` instead of `changeset/2` would crash `cast_embed` at
  runtime. `SourceFiles.embedded_changeset_issues/1` scans all the source files together.

They come back as `{:error, {:validation, [msg]}}`, and the model that wrote the code reads them. Add
new recurring-mistake checks here rather than re-explaining them in prompts.

## Security Rules

- **Handler style enforced:** Pure functions returning maps. No Plug.Conn manipulation.
- **Allowlist:** `AstValidator` rejects every module, Erlang function and compile hook that `LLM.SecurityConfig` does not list, including other parts of Blackboex. Nothing else needs to be named to be blocked.
- **No dynamic calls:** `variable.fun()` is rejected, and so are `apply`, `&apply/3`, macros, `defdelegate`, `defimpl` and `quote`.
- **Run the AST that `validate/2` returns, never the text:** `AstHardener` rewrites `data.field` to `HandlerRuntime.field/2`, because Elixir would call a function if `data` were an atom (`m = :os; m.getenv`).
- **Definitions:** user modules cannot reuse the name of an existing module, and helper files can only contain modules, which stay in the namespace of the API.
- **Request data:** `BufferedConnAdapter.wrap/1` removes the cookies, the credentials, `private` and `secret_key_base` from the conn that user code can reach.
- **One validator for everything:** APIs (`Compiler`), API tests (`TestRunner`), flows (`FlowExecutor.CodeEvaluator`) and playgrounds (`Playgrounds.Executor`). Never call `Code.eval_*` or `Code.compile_*` on user code anywhere else.
- To allow something new, add it to `SecurityConfig` and check that it cannot call a module given as data, create atoms, or reach files, network, processes or global state.

## Runtime Env Vars

`HandlerTables` (`handler_tables.ex`) gives the handler the tables of its project: `table_find`,
`table_get`, `table_insert`, `table_update`, `table_delete`. `Sandbox` receives the `:project_id`; in
the tests of an API there is none, and the tables start empty and live in memory.

Handlers and helper files read project env vars with `env("NAME")`, which returns `nil`
when the variable is not set. `DynamicApiRouter` loads them
(`ProjectEnvVars.load_runtime_map/1`) and passes them to `Sandbox.execute_plug/3` as `:env`.
`HandlerRuntime` keeps them in the sandboxed process, and `ModuleBuilder` imports `env/1`.

- Error messages go through `HandlerRuntime.error_detail/1` or `sanitize/2`, which replace
  the values with `{{env.NAME}}`. Never return `Exception.message/1` directly.
- `TestRunner` never loads the real values. API tests set theirs with `put_env/2`.
- `System.get_env/1`, `:os.getenv/1` and `Application.get_env/2` are blocked by
  `LLM.SecurityConfig`.

## Sandbox Constraints

| Where | Timeout | Heap (words) |
|-------|---------|--------------|
| `Sandbox.execute/3`, `execute_plug/3` defaults | 5 s | 10,000,000 (about 80 MB) |
| Published API calls (`DynamicApiRouter`) | 30 s | 10,000,000 |
| `Testing.TestRunner` | see `testing/AGENTS.md` | 20,000,000, capped at 50,000,000 |

**Response path:** HTTP servers accept a response only from the request process. The
module writes to `BufferedConnAdapter`, and the caller sends the result. `Plug.Test`
does not enforce this, so keep `DynamicApiRouterHttpTest` (real Bandit server) green.

## Gotchas

1. **Module.create/3 persists until purge** — always call `Compiler.unload/1` before recompiling same module.
2. **Dynamic modules lost on restart** — Registry reloads from DB on init. Never clear `source_code` on a published API.
3. **Schema extraction facade** — callers outside CodeGen use `CodeGen.extract_schema_attrs/1`; do not duplicate `SchemaExtractor` conversion logic in agent or API contexts.
4. **SecurityConfig drift guard** — change `SecurityConfig` first when the policy changes. `ast_validator_test.exs` lists known escapes: add one for every hole found.
5. **ExUnit module leak** — use `SandboxCase` instead of `use ExUnit.Case` in generated tests.
