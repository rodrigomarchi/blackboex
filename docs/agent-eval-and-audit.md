# Agent Eval & Audit

Operational reference for evaluating and auditing the Blackboex agents, derived
from `DenisSergeevitch/agents-best-practices` and adapted to our **deterministic
pipeline** design (the model proposes whole artifacts; Elixir code compiles,
validates, and surfaces results).

## Eval harness

Deterministic, CI-safe regression gate — see `apps/blackboex/lib/blackboex/eval/AGENTS.md`.

- `mix blackboex.eval` — scored report (injection / security / golden), exits 1 on failure.
- `mix test --only eval` — same cases as ExUnit (`Blackboex.EvalTest`).
- **Incident → regression loop:** every fixed prompt-injection or harness bug
  becomes a permanent `%Blackboex.Eval.Case{}` so it can never silently regress.

Coverage today (deterministic layers): prompt-injection framing across all five
families + the fix loop; security/validator rejection (File/System/atom/`elsif`/
embedded `changeset/1`/disallowed module/`conn`); golden compile+lint.

Not yet covered (designed, deferred): grading the model's *actual output quality*
needs a record/replay (cassette) LLM client; live runs would be manual/nightly.

## Trace-audit checklist

Every agent run should be answerable from `agent_events` + `llm_usage` +
`[:blackboex, :llm, :call]` / `[:blackboex, :codegen, *]` telemetry:

| Audit question | Where it's answered |
|---|---|
| What did the agent try to do? | `agent_runs.run_type` + seq-0 `user_message` event |
| What data did it use? | conversation events (user message, current artifact, history) |
| What tool/phase changed state? | `agent_events` `:tool_call`/`:tool_result` (tool_name, tool_success) |
| What did it cost? | `llm_usage` (input/output tokens, cost_micros); telemetry tokens |
| Was the prompt cache hit? | `[:blackboex, :llm, :call]` `cache_read_tokens`/`cache_write_tokens` |
| What failed and why did it stop? | terminal `:agent_run_failed`/`:partial` + `error_message`/`validation_report` |
| Could it be safely re-run? | runs are idempotent per `subject_id`; `ArtifactProposal` is draft-until-accepted |

### Invariants the audit relies on

- **Every pipeline exit is a structured observation** (no silent drops) —
  `Pipeline.Validation` returns `{:ok,_}`/`{:error,message}` for every path;
  `ChainRunner` maps to `:completed`/`:partial`/`:failed`.
- **Draft/commit separation** — agent output is a pending `ArtifactProposal`;
  files/versions/runtime change only on user acceptance.
- **User-facing errors are generic** — raw provider/exception detail stays in
  sanitized logs only.
- **Code-enforced safety, not prompt-only** — `AstValidator` + `SecurityConfig`
  + `Compiler` deterministic checks are the gate; prompts only guide.

## Pre-change checklist (prompt or pipeline edits)

1. Add/extend an eval case for the behavior you changed.
2. `mix blackboex.eval` green; `make test` + `make lint` clean.
3. For prompt edits: confirm injection framing still present (`:injection` cases).
4. For validator edits: confirm the new rejection has a clear message the fix
   loop can act on, and prose in `PromptFragments` points to the enforcement.
