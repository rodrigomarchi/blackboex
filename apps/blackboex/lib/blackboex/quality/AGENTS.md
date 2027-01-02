# AGENTS.md — Quality Context

Tests of what a flow answers, above all of its AI. Facade: `Blackboex.Quality` (`quality.ex`).

| Module | Role |
|--------|------|
| `TestCase` | Table `quality_cases`: `name`, `input`, `request` (the webhook, when it came from one), `answers` and `checks` |
| `Check` | One thing that a good answer has. In a result, also `passed` and `reason` |
| `Run` | Table `quality_runs`: the cases of a flow on one version, with `total`, `passed` and what the AI cost |
| `Result` | Table `quality_results`: how one case went. `error` means there was no answer to check, or no AI to check it |
| `Runs` | Starts a run, and tries one case |
| `Grader` | The rules, and the question to the AI |
| `QualityQueries` | Queries |
| `Workers.QualityWorker` | One job for each case |

## Public API

| Function | Returns | Description |
|----------|---------|-------------|
| `max_cases()` | `50` | For each flow |
| `list_cases(flow)`, `get_case(flow, id)` | `[TestCase.t()]`, `TestCase.t() \| nil` | Only of that flow |
| `change_case(case, attrs)` | `Ecto.Changeset.t()` | |
| `create_case(flow, attrs, user_id)`, `update_case(case, attrs)`, `delete_case(case)` | `{:ok, case} \| {:error, changeset \| :too_many}`, `:ok` | Also keeps the files that the case has |
| `keep_examples(flow, examples, user_id)` | how many | The examples that proved a change of the AI, when a person accepts it. Never the same one twice |
| `case_from(execution, flow)` | `TestCase.t()` | Not saved: the input and what the outside answered that time |
| `start_run(flow, version, user_id)` | `{:ok, run} \| {:error, :no_cases \| :not_found \| :running}` | One at a time for each flow |
| `run_case(result_id)` | `:ok \| :running` | For the worker |
| `list_runs(flow, count)`, `load_results(run)`, `run_before(run)` | `[run]`, run, `run \| nil` | The newest first |
| `changes(run, before)` | `%{case_id => :better \| :worse \| :same \| :new}` | |
| `subscribe(flow_id)`, `broadcast(flow_id)` | `:ok` | The message is `:quality_changed` |

## Checks

| Kind | Passes when |
|------|-------------|
| `has`, `has_not` | The text is there or not, in any case of the letters |
| `equals` | It is the same value |
| `at_least`, `at_most` | It is a number in the limit |
| `ran`, `not_ran` | The step (`n2`) or the tool of an AI step (`n2:find_order`) ran or not |
| `ai` | A model says that the answer is as a person described |

`field` is a path such as `order.total` or `items.0`. Without it, the check is of all the answer.

## Rules

- A case never calls the outside, except the AI of the flow, which is what is tested. `answers` has what
  the others say, by the key of `FlowExecutor.outside/1`. Without an answer the result is an `error`.
- An execution of a case has the kind `case`. It is not in the history of the flow or in its numbers,
  but what its AI spends counts for the limits.
- A case whose input has a `conversation_id` runs as a message of a chat: its AI gets the same
  instructions.
- All the `ai` checks of a case go in one question, with the input and the answer as data.
- The queue `quality` is apart, so tests never delay a real flow. A case continues after a deploy.
- Runs go away with the history of the project (`HistoryQueries`). Cases stay.
- A package of a flow has no cases: they have the data of people.

**Test fixture:** `quality_case_fixture/1` (`QualityFixtures`). `stub_objects/1` (`LlmFixtures`) answers for the AI that checks.
