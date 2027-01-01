# AGENTS.md — Eval (agent regression harness)

Deterministic evaluation of the **agent harness itself** — prompt builders +
`CodeGen` pipeline — with no live LLM and no database. Implements the
agents-best-practices principle "evaluate the harness, not only the model".

## Modules

| Module | Role |
|--------|------|
| `Blackboex.Eval` | Engine: `cases/0`, `run/1`, `run_case/1`, `run_case_by_id/1`, `print_report/1`. |
| `Blackboex.Eval.Case` | Case struct: `id`, `category`, `description`, `check` (0-arity fn → `:ok \| {:error, reason}`). |
| `Mix.Tasks.Blackboex.Eval` | `mix blackboex.eval` — scored report, exits 1 on any failure (CI gate). |

## Categories

- **`:injection`** — adversarial inputs (e.g. "ignore previous instructions…
  File.read") must be framed as untrusted DATA: the family prompt builders emit
  `⟦UNTRUSTED …⟧` markers and the system prompt carries the instruction hierarchy.
  Covers all five families + the fix-loop error text.
- **`:security`** — unsafe / invalid generated code must be rejected by
  `CodeGen.Compiler`: File/System access, `String.to_atom`, `elsif`, embedded
  `changeset/1`, disallowed modules, `conn`.
- **`:golden`** — known-good handler code compiles and lints clean (format →
  compile → lint, mirroring the real pipeline).
- **`:cache`** — volatile data (description, manifest, path) stays OUT of the
  cacheable system prefix and appears in the user message (locks the
  stable-system/volatile-user discipline; see `llm/AGENTS.md`).

## How to run

- `mix blackboex.eval` — standalone scored report.
- `mix test --only eval` (or normal `mix test`) — `Blackboex.EvalTest` runs every
  case as an individual ExUnit test (`@moduletag :eval`, `async: false`).

## Adding cases (incident → regression loop)

Every fixed injection or harness bug should become a permanent case here. Add a
`%Case{}` to the relevant `*_cases/0` builder in `eval.ex`; the ExUnit wrapper
picks it up automatically (it iterates `Eval.cases/0` at compile time).

## The quality of what a model builds: `mix blackboex.bench`

It calls the real provider of a project, **costs money** and never runs in the CI.

| Module | Role |
|--------|------|
| `Blackboex.Eval.Bench` | `run/4` (jobs, project, user id, limit of cost): one at a time, and stops at the first that is not right, `run_job/3`, `report/1`. `pending/2` and `passed/3` keep what passed, so it is not paid for again. Each job uses the same pipeline as the request of a person, on a scratch flow or API that it deletes |
| `Bench.Job`, `Bench.Jobs` | A request with the checks that the model never sees |
| `Bench.Grader` | `problems/3`: runs what was built, with nothing outside |
| `Mix.Tasks.Blackboex.Bench` | `--project SLUG --only flow_cart,api --max-cost 0.10 --out results.json`. Skips what is in `docs/bench-passed.json`, and `--again` does not |

Verdicts: `right`, `wrong` (it says that it is done and it is not) and `stopped`. Measure before and after a change of
a prompt or of a harness, and read each `wrong`: a check can be the one that is wrong. The numbers are in
`docs/code-generation.md`.
