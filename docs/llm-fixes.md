# Fixes before the first test with a real AI provider

Result of an audit of every feature that calls a model, made on 2027-01-01 at commit `65aeba61`.
A real provider costs money, so these problems must end first.

## How to use this file

- **Status: the five stages and the second audit are done.** Next are the tests with a real provider, when
  the user asks.
- Work from stage 1 to stage 5. Finish one before the next one starts.
- `[ ]` to do, `[~]` started, `[x]` done and verified. Mark a task in the same commit as its code.
- Open the code before you change it. The lines here are of the commit above and they move.
- If the code does not agree with this file, the code is right: correct this file and say so.
- Write each surprise under **Learned**.

Each problem says how we know it:

- **Measured**: seen with a fake provider on localhost, compatible with OpenAI.
- **Read**: it follows from the code, and nobody ran it. Write the test that shows it first. If that
  test passes without a fix, there is no problem: write it under **Learned**.

A stage is done when:

1. The tests came first, and failed for the reason that the problem describes.
2. `make test` and `make lint` pass.
3. The `AGENTS.md` files, the changelog, the guide when a person sees the change, and this file agree.

Never call a real provider, and never use a real key, in any of the stages.

## How it was before

| Area | Generation | Check | Fix by the model |
|---|---|---|---|
| API | Plan, handler, helpers, tests, docs | Format, compile, lint, run the tests | 3 to compile, 3 for the tests. The generation of the tests has 3 more |
| Flow | One call, all the JSON | `BlackboexFlow.validate/1` | None |
| Page | One call, all the markdown | Only that there is a block | None |
| Playground | One call, all the code | Only that there is a block | None |
| AI step | Text, tools or fields | The fields | Asks again, without saying what was wrong |

The four agents give a proposal, and only a person applies it.
Paths below are inside `apps/blackboex/lib/blackboex/`, unless they say another app.

## How it works now

| Area | Generation | Check | Fix by the model |
|---|---|---|---|
| API | Plan, only the files that change, tests, docs. At most 40 calls and 20 minutes | Format, compile, lint, run the tests | 2 for an answer that cannot be read, 3 to compile, 3 for the tests, 3 to write tests that run |
| Flow | One call, all the JSON. 10 minutes | The same as the activation (`FlowExecutor.Check`) | 2 |
| Page | One call, all the markdown. 10 minutes | There is a block, and it ends | 2 |
| Playground | One call, all the code. 10 minutes | The same as the Executor, without running | 2 |
| AI step | Text, tools or fields | The fields | The model hears what was wrong |
| Every call | 180 s of silence, or 10 minutes for an object. At most 5 repeats and only when the provider is busy or down | The answer has its end | - |

## Problems

| # | Problem | Where | Known by | Stage |
|---|---|---|---|---|
| 1 | The approved plan never reaches the model: the run gets only the first message, and `approved_plan_id` only changes the status of the plan | `agents/engine.ex:123`, `agents/adapters/*` | Read | 4 |
| 2 | Long content is cut, and the model must give it back complete. The end can be lost when a person accepts | `agents/user_prompt.ex:12`, `llm/prompts.ex:11` and `:192`, `agent/code_pipeline.ex:32`, `agents/plan_generator.ex:26` | Read | 2, 3 |
| 3 | An incomplete answer is a success. A connection that drops gives `{:ok, text, :incomplete}`. `:length` is only checked in the text of the AI step. A cut flow becomes an "explanation" | `llm/operation.ex:427`, `flow_executor/nodes/ai.ex:142`, `flow_agent/definition_parser.ex:53` | Measured (`:incomplete` and `:length` of the client), read (the rest) | 1 |
| 4 | An invisible character (U+200B) goes before each fence of the current content, and nothing removes it from the answer | `llm/prompt_sanitizer.ex:54`, `page_agent/content_parser.ex` | Read | 2 |
| 5 | Code that compiles is lost when the tests cannot be generated, or when the 7 minutes end. A run has at least 7 calls, one after the other | `agent/code_pipeline.ex:81`, `agents/session.ex`, `agents/adapters/api.ex:43` | Read | 3 |
| 6 | The default timeout is short and repeats. An answer of 40 s: 4 requests of 30 s without streaming, and an error after 30 s of silence with it. The default changes by provider. Only the AI step sets one | `llm/operation.ex:251`, `llm/req_llm_client.ex` | Measured | 1 |
| 7 | The tests and the docs of an API lose options of the integration: prices, headers, timeout, limits, `integration_id`. Without a price the cost is 0 and the limit of spending does not work | `testing/test_generator.ex:268`, `docs/doc_generator.ex:59` | Read | 3 |
| 8 | Errors of a stream are not recognized: 401 and 429 come in the `cause` of `ReqLLM.Error.API.Stream`. A wrong key looks like a provider that is down, and the AI step tries up to 7 times | `llm/operation.ex:537`, `llm/req_llm_client.ex:112`, `flow_executor/nodes/ai.ex:341` | Measured (the error), read (the step) | 1 |
| 9 | A call that fails is not in `llm_usage`, and the provider may charge it | `llm/operation.ex:277` | Read | 1 |
| 10 | A flow that is not valid has no fix, and the person sees only "Agent failed" | `flow_agent/definition_pipeline.ex`, `agents/chain_runner.ex` (`format_error`) | Read | 2 |
| 11 | The API agent ignores the history of the chat | `agents/adapters/api.ex:59` | Read | 3 |
| 12 | Every error counts for the circuit breaker: five requests with HTTP 400 in a minute stop the integration | `llm/operation.ex:277` | Read | 1 |
| 13 | The second try without streaming waits for an exception, and ReqLLM returns `{:error, _}`. The test raises, so it passes | `agents/single_call.ex:75`, `agent/pipeline/budget.ex` | Measured | 1 |
| 14 | The button that tests an integration only asks for a text | `llm.ex:62` | Read | 5 |
| A | The test runner puts the helpers after the handler, and the compiler puts them before. `%Request{}` in a handler should compile and fail in the tests. The runner also keeps a `defmodule Handler` that the compiler removes. The real error goes only to the log | `testing/test_runner.ex:51` and `:154`, `code_gen/module_builder.ex`, `code_gen/compiler.ex` | Read | 3 |
| B | The prompts disagree. A helper must be a module, and its rules say "NOT a full module". The guide has `/src/request.ex`, and `ensure_minimum_files` adds `/src/request_schema.ex`: two `Request` | `llm/prompt_fragments.ex:105`, `llm/templates.ex:265`, `agent/code_pipeline.ex:341` | Read | 3 |
| C | The code ends at the first fence, also inside a `@doc` | `agent/pipeline/code_parser.ex:11`, `llm/prompt_parsers.ex:15` | Read | 3 |
| D | An edit that does not find its text changes nothing, and the log of the run says "Fix applied". The try is gone and the model does not know | `agent/pipeline/generation.ex:346`, `agent/pipeline/validation.ex:191` | Read | 3 |
| E | The page editor hides the reason of a failure, also the limit of spending | `apps/blackboex_web/lib/blackboex_web/live/page_live/edit.ex:366` | Read | 2 |
| F | When the fixes of the tests fail, the result keeps the first code, not the last one that compiled | `agent/code_pipeline.ex` (`finalize`) | Read | 3 |
| G | The report of validation of the live API changes before a person accepts the proposal | `agents/adapters/api/pipeline_bridge.ex` | Read | 3 |
| H | The approximate replace uses positions of the normalized text on the original text, so it can change the wrong place | `DiffEngine.replace_fuzzy` | Read | 3 |
| J | A generated flow could be valid and still not run: only the activation looked at the connections and at the code of the steps | `flow_agent/definition_pipeline.ex` | Measured | 2 |
| K | The API agent compiled with the module name of the API that is published, so code that nobody accepted could answer its calls | `agent/pipeline/validation.ex` | Measured | 3 |
| L | The tests of the templates use the modules of the helper files by their short name, and failed in the real runner. The test of the templates hid it, because it wrote the names again. Two runs at the same time also shared the module of the tests | `testing/test_runner.ex` | Measured | 3 |
| M | The page editor lost the reason of a failure when it opened again, and the timeline of an API never had it | `page_live/edit.ex`, `api_live/edit/chat_live_helpers.ex` | Measured | 5 |
| I | Old docs mention InstructorLite, which is not used | `llm/schemas/generated_endpoint.ex` | Read | 3 |

## Decisions

Taken by the agent and shown to the user, who did not object. The user can change them.

- **Long content:** the limit goes up to 200,000 characters. Above it the agent refuses, with a clear
  message, before any call. Never cut in silence what the model must give back.
- **Change of an API:** the model writes only the files that must change. The others stay as they are,
  and are compiled and tested together with the new ones.
- **A failure without a cost:** recorded as a call of unknown cost. Never invent a number. So the
  limit in the panel of the provider is still necessary.
- **No backward compatibility:** one way to do each thing.

## Stage 1: the layer of LLM

- [x] 6: one default `receive_timeout` of 180 s for every call, text, stream and object. The
      integration can change it
- [x] 6: a timeout is never repeated. ReqLLM has only one number of retries for every cause, so look
      at how to keep the retry of 429 and 5xx without the one of a timeout
- [x] 6: one place repeats. Today the retries of ReqLLM multiply the ones of the AI step
- [x] 8: one function translates the errors, and looks inside `cause`. Remove the copy in the client
- [x] 8: a wrong key is never tried again
- [x] 3: `:incomplete` and `:length` are errors, with a message for people, in text, stream and object
- [x] 12: only failures of the provider open the circuit: timeout, connection, 5xx, 429. Not 400 or 401
- [x] 9: a call that fails is recorded, with an unknown cost. It may need a migration
- [x] 13: decide if the second try stays. If it does, it works with `{:error, _}`, clears the screen,
      and never runs after a timeout, a wrong key or a refusal

## Stage 2: page, playground and flow

- [x] 2: the new limit, and the refusal before the call
- [x] 4: what the model gives back has no invisible character. Keep the protection of the prompt
- [x] 10: a flow that is not valid goes back to the model with the error, at most 2 times
- [x] 10: the same for a playground that `ASTValidator` refuses, with the modules of the Executor
- [x] An answer without a block goes back to the model, in the same limit of 2
- [x] The cost of a run adds all its calls, also when it fails
- [x] 10, E: the person sees the real reason, without internal details
- [x] The timeout of a run has room for the fixes. Today it is 3 minutes, as long as one call. Change
      also the text of the screens that say "3 min"

## Stage 3: the agent of APIs

- [x] 7: the tests and the docs use all the options of the integration
- [x] A: the compiler and the runner build the code in the same way, from one function
- [x] A: an error to compile the handler in the runner goes to the model
- [x] B: one rule for the handler and one for the helpers, and one name for each file in all prompts
- [x] B: do not force 4 files when they are not necessary
- [x] C: the block ends at its own fence, at the start of a line
- [x] D: an edit that was not applied says so to the model, with the text that it did not find
- [x] 2: the limits of `prompts.ex`, `code_pipeline.ex` and `fix_prompts.ex` follow the decision
- [x] The model writes only the files that change
- [x] 5: code that compiles always becomes a partial proposal: tests that cannot be generated, limit of
      calls, limit of spending, timeout. The Session kills the task, so what is ready must live
      outside of its process dictionary
- [x] 5: more time for a run. `@interrupted_after_ms` of the Engine (10 minutes) must stay longer than
      every timeout
- [x] 11: the history goes in the request
- [x] F: the result is the last code that compiled
- [x] G: the report goes to the API only when a person accepts the proposal
- [x] H: the replace finds the right place in the original text, or says that it did not find it
- [x] I: the docs say what the code does

## Stage 4: the approved plan

- [x] 1: the title, the steps and the criteria of the plan go in the request of the execution
- [x] 1: in the four agents, from one place
- [x] 1: with the text that the person approved (`markdown_body`)
- [x] 2: the planner sees the content with the same limit as who executes

## Stage 5: rehearsal without cost

- [x] A fake provider on localhost, in the tests: an answer that is cut, a slow one, silence in the
      stream, 400, 401, 429, 503, and long content. `Blackboex.NetworkGuard` stays on
- [x] Each agent and the AI step go through these cases, from the request to what the person sees
- [x] 14: the button tests a text, a stream, a tool and an answer with fields, and says which one failed
- [x] Look at the screens of a failure and of a partial result

## Tests that say today what is wrong

They changed with the fix:

- `test/blackboex/agent/code_pipeline_test.exs`: "in the tests stops the run" (5), and "an answer
  without edits changes nothing" stays, but the run must know (D)
- `test/blackboex/page_agent/prompts_test.exs`: "truncates very long content_before" (2)
- `test/blackboex/agents/single_call_test.exs`: "asks again without streaming when the stream raises" (13)
- `test/blackboex/agents/engine_integration_test.exs`: "approve_and_execute approves a leaf plan..."
  does not look at what the model receives (1)

## Second audit

Made on 2027-01-01, after the stages, at commit `1c2b4acf`. Everything here is fixed. Y and Z come from the
documentation of Claude and from the requests that we send: only the real provider confirms them.

| # | Problem | Fix |
|---|---|---|
| N | The example of an API in one file did not compile: the compiler took the first module and the last `end` for a wrapper. The model copies it, so every small API would fail | Only one module around everything is a wrapper |
| N2 | The example of nested schemas used a type `t()` that does not exist | `struct()` |
| O | An explanation of a flow with a piece of JSON was taken as a change | JSON without `nodes`, after `Answer:`, is text |
| P | A Claude model that the catalog does not know, in Bedrock, Vertex or Azure, had a limit of 1,024 tokens | It gets the limit of the others |
| Q | The AI step without a reader asked for the whole answer at once: 180 s for all of it, and nothing from a provider that only streams | Every text is a stream. `generate_text` is gone |
| R | A flow inside another one stopped after 30 s, and as a tool after 120 s, with paid calls in the middle | 10 minutes, from one place |
| S | The schema of the grader was open inside, and a verdict without yes or no could crash the job, which repeats | Closed, and a bad verdict is an error of the run |
| T | An object had no limit of tokens of ours, and ended after 180 s | 16,000 tokens and 10 minutes |
| U | The prompts asked for explanations in English | The language of the request |
| V | The prompt of the tests did not say that there is no `setup` | It does |
| W | The start of a flow had a timeout that did nothing | Removed |
| X | The preview did not find a block with a longer fence | It does |
| Y | Every object of Claude came from a tool that the model must call. Opus and Sonnet 5.5 and later, and Fable 5.1 and later, refuse that with HTTP 400: no fields, no plans, no judge | The schema is the format of the answer, in Anthropic, Bedrock, Vertex and OpenRouter |
| Z | Claude can stop because the answer does not fit the schema, and ReqLLM does not know that reason: a cut object would pass | It is an incomplete answer |
| AA | The catalog did not know Opus 5.6: no price, so no limit of spending, and the options of old models, which it refuses | `llm_db` 2026.12.4, with `req_llm` 1.34.0, which reads its new format |
| AB | The new catalog has prices that depend on the region, the speed or the hour. When the answer does not say them, ReqLLM gives no cost: $0, and no limit of spending, in Claude, OpenAI, Google and DeepSeek | The usual price of the catalog |

Limits that stay, because they are of the library or of the provider:

- The usual price is not always the exact one. DeepSeek, for example, costs twice as much in its busy hours.
  The invoice of the provider is what counts.
- In Azure, ReqLLM always asks Claude for an object with a tool, so the newest Claude models cannot fill
  fields there. The button **Test** shows it.
- In Vertex, the format of the answer needs the feature `structured_outputs` allowed in the organization of
  Google Cloud. An older Claude can go back with the option of the integration.

## After the stages: the real provider

Only when the user asks. They choose the provider and create the key.

1. A key only for this, with a limit of spending in the panel of the provider
2. A low monthly limit in the project
3. From cheap to expensive: button of the integration, short page, playground, flow, AI step with fields
   and tools, documents, agent of APIs
4. Write here the tokens, the cost and the time of each one

Only this shows the quality of the answers, the time of the agent of APIs, and how each model takes the
structured answers.

## Learned

- **Update `req_llm` and `llm_db` together.** The new catalog alone made every Claude cost $0. Since 1.34, ReqLLM
  publishes only a small sample of its recordings, so ours stay the ones of 1.33.
- **A model newer than the catalog has no price**, and ReqLLM sends it old options. Run
  `mix deps.update req_llm llm_db` before the use of a new model, or write its prices and limits in the integration.
- **The examples of a prompt are code.** Nobody compiled them, and two were wrong. `PromptExamplesTest` does.
- **A test that calls ReqLLM with its own options proves nothing about ours.** One said that Claude accepts our
  objects, and did not use the option that we add (Y). Test through `Blackboex.LLM`.
- **ReqLLM closes only the first object of a schema** for Anthropic.

- **ReqLLM gives `:error` for each finish reason that it does not know**, such as the `"tool_call"` of DeepSeek
  in Azure, and loses the reason in streams of the OpenAI models of Bedrock. To treat every `:error` as
  a failure would break good answers. The recorded answers of ReqLLM (`ProviderReplayTest`) found it.
- **ReqLLM has one number of retries for every cause**, so it gets 0 and `LLM.Operation` repeats.
- **The errors of a stream are inside others**: the 401 is in the `cause`. Only `LLM.Failure` reads them.
- **An exception in a test of ReqLLM proves nothing**: it returns `{:error, _}`. That is why problem 13 had a
  test that passed. Use `Blackboex.FakeProvider`, which is a real server.
- **The retry without streaming (13) is gone.** It asked for the same again, could be paid twice, and no
  provider of the catalog needs it: what says that a model streams is its catalog, or the integration.
- **A test that helps the code hides problems.** The one of the templates rewrote names by hand (L).
- **A cost that is unknown is different from zero**: the row has the name of the error, and the screen of
  spending counts it.
- A false warning about `User` and `preferences` in the tests of the web is an old build:
  `MIX_ENV=test mix compile --force`.
