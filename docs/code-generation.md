# How the AI builds code: the new harness

Design for flows, APIs and playgrounds, written on 2027-01-01 during the
[tests with a real provider](llm-real-tests.md). **Status: done, each kind with less than what this page first
planned. See [What we built](#what-we-built) and [The harder requests](#the-harder-requests).**

## Why

The same request for a flow ran twice and gave two different rules: in one, a VIP customer gets 5% in every
order; in the other, only in the ones of 500 or more. Both passed our checks. They ask whether the code *can*
run, and nobody asks whether it does what the person wanted.

| # | What we do today | Where | Problem |
|---|---|---|---|
| 1 | The tests of an API are written after the code, by a model that reads it | `Pipeline.Generation.write_tests/2` | They confirm the code, mistakes included |
| 2 | "Prefer fixing the TESTS over the source" | `Agent.FixPrompts.fix_tests/3` | The easy way to pass is to change the test |
| 3 | A flow never runs before the proposal | `FlowExecutor.Check` | Only its form is known |
| 4 | The code of a flow is text inside JSON, and a small change writes all of it again | `FlowAgent.Prompts` | More mistakes, slower, and steps that should not change can change |
| 5 | Each fix of an API is a new conversation | `Pipeline.Validation` | The model does not know what it tried, only a log |
| 6 | Nothing says what was ambiguous in the request | All | The person finds out later |
| 7 | 4 fixed examples are 73% of the prompt of a flow, and the API has no complete example. We have about 50 that work | `FlowAgent.Prompts.Examples` | The model reads much that does not help, and misses what does |

## The cycle

```mermaid
flowchart LR
  r[Request] --> u[1. Understand]
  u -->|examples and assumptions| b[2. Build, with tools]
  b --> p[3. Prove]
  p -->|what failed| b
  p -->|all pass| s[4. Show]
```

**1. Understand.** One call that reads the request and what exists, and never the new code. It gives examples
(input, what the answer must have, what each outside service answers) and the assumptions it made.
With **Plan first**, the person reads and changes them before anything is built.

**2. Build.** One conversation with tools, until the model says that it finished.

**3. Prove.** The harness decides, not the model: it compiles, runs every example, and gives back the real result.

How much an example counts depends on who wrote it:

| Example | When it fails |
|---|---|
| A person wrote it, or approved it in **Plan first** | The result is wrong. The model must fix the code |
| The model wrote it | Only a sign. The model sees the real values of each step, without "pass" or "fail", and decides whether the code or the example is wrong |

This matters: when models debug with the tests that they wrote, easy tasks get **worse**, because many of those
tests are wrong [1]. The same cycle with right tests makes them better. So the model never changes an example in
silence. It disputes one, with a reason, and another call that sees only the request and the example decides.
What they do not agree on goes to the person.

**4. Show.** The proposal has the examples with their results, and the assumptions. When something still fails it is
partial, and says what. After **Accept**, the examples stay: as cases of **Quality** in a flow, as tests in an API.

## Context: examples, prompt or tools?

| What | How the model gets it | Why |
|---|---|---|
| Rules that are always true: sandbox, form of the result, safety | System prompt, short and always the same | Every request needs them, and the provider can cache them |
| What the project has: tables, collections, APIs, flows, names of env vars | Message of the request | It changes, and is small |
| Steps of a flow and functions of the platform | A list of one line each in the prompt, and the tool `read_reference` | A request uses 3 or 4 of them |
| Complete examples | A list of one line each in the prompt, and the tool `read_example` | See below |

**Do we need RAG?** We need the retrieval, and not a search by vectors. There are about 50 examples, 90,000 tokens
in total: too many for each prompt, but their list fits in one. The model reads the list and opens the ones
that it needs. A search by vectors needs embeddings, which DeepSeek and others do not have, and gives a
second thing to keep right. Look at it again with hundreds of examples, or when the model opens the wrong ones.

The examples are the templates of the product. Their tests already prove that they work, so there is no second copy.

## Tools

| Tool | What it does |
|---|---|
| `read_file` | Reads a file of what is being built |
| `write_file` | Writes a new file |
| `edit_file` | Changes one part: the old text, which must be there only once, and the new one |
| `check` | Compiles, and says each problem with its file and line |
| `run_examples` | Runs all of the examples, or one, and gives the input, what was expected and what came |
| `read_reference`, `read_example` | See above |
| `dispute_example` | Says why an example does not agree with the request |

- An error says what to do next, and never shows internal details.
- Each tool has a limit for what it gives back.
- They work on a copy, in memory. Nothing changes before **Accept**.
- A flow is a small set of files: `flow.json` with the steps and how they connect, and one file of code for each step
  that has some. The harness joins them.

**Code in the arguments of a tool is code inside JSON**, which is problem 4 again. In a test of 2024 every model wrote
better code in plain text, also an older DeepSeek [2], and Anthropic gives the same advice [3]. Newer models are trained
with tools, and that test is old. So we measure two ways to write, and keep only one: the arguments of the tool, or
a block of text in the answer.

To change a part, we use search and replace, which we already have: it is the best format for large models, and much
better than a unified diff [4].

The list of tools never changes during a run, and the conversation only grows. The provider can then use its cache.

## Limits

- Turns, time and money for each run, next to the limits of the project.
- The same failure three times: stop, and give a partial result.
- Running an example never acts outside. Flows use `FlowExecutor.Rehearsal`, and the code of an API runs in the
  sandbox of its tests. A playground that calls outside is only checked, and the proposal says so.
- A model without tools cannot build code. The button **Test** already finds this, and the chat must say it.

## What does not change

- A page is text, with nothing to run: one call is enough. Use the simplest thing that works [3].
- Proposals, **Accept**, versions, spending and the sandbox.

## How we know that it is better

No change of prompt or harness is kept because one case worked. A set of requests, with checks that we write and the
model never sees, runs on both harnesses with the same model. One at a time, as in [Spend little](#spend-little).

| We measure | Why |
|---|---|
| Requests that pass the hidden checks | The one that matters |
| Results that say "done" and are wrong | The worst case for a person |
| Steps or files that changed without need | Edits |
| Calls, tokens, cost and time | The price of being right |

The set has flows, APIs and playgrounds, new ones and changes, clear requests and ambiguous ones. It runs by hand, never in
the CI, because it costs money. The new harness replaces the old one only if it is better in the first two lines.

Each part of the cycle costs calls, so each one must earn its place: we also measure without it. A part that does not
help goes out [5].

## Spend little

- First a fake provider and recorded answers, which are free.
- Then **one** request to the real provider. Look at the result, correct what is wrong, and only then ask again. Many at
  the same time repeat one mistake many times. `mix blackboex.bench` works like this: one at a time, and it stops at
  the first that is not right.
- What passed does not run again. `docs/bench-passed.json` has it, and the command skips it. A job comes back when its
  request or its checks change, and with `--again`, which is only for a change in how that kind is built or another
  model. The first measure ran everything three times, six at once, and cost $0.44.
- The saved result (`--out`) is enough to look at a problem, or to correct a check, without a new call.
- Say the expected cost before a run of more than a few cents.

## The numbers of today

`mix blackboex.bench` on 2027-01-01, `deepseek-v4-flash`, 15 requests, three times each, with the two fixes of prompt of that day:

| | Right | Wrong, and says it is done | Stopped | Calls | Tokens | Cost | Time |
|---|---|---|---|---|---|---|---|
| Flow | 26 of 27 | 1 | 0 | 1.2 | 16,170 | $0.0020 | 10 s |
| API | 10 of 12 | 1 | 1 | 7.3 | 93,040 | $0.0318 | 164 s |
| Playground | 6 of 6 | 0 | 0 | 1.0 | 1,665 | $0.0005 | 4 s |

- **Flow: the small harness works.** The one that is wrong leaves `status` empty for an expense of up to 100. To run it once
  shows it. Two others looked wrong because our check was too strict.
- **API: here is the problem.** It takes 16 times longer than a flow, and up to 398 s. A small API gets from 160 to 685 lines in up to 4
  files. In the wrong one a price of 0 gives an error, after 398 s and with all its own tests green.
- **The requests are too easy** for flows and playgrounds: almost everything passes, so they cannot show that something is better.
  Each one says every rule, and the real requests do not.

So we do not build the whole cycle for everything. Each kind gets only what its numbers ask for:

| Kind | What changes |
|---|---|
| API | The whole cycle, in place of the pipeline of today |
| Flow | One call as today, then **Understand** and **Prove**: run the examples, and give the model what came |
| Playground | One call as today. Run it when it calls nothing outside |

## What we built

**API** (`Blackboex.Agent.CodePipeline`): understand, build, prove, and the docs at the end. No tools: the model writes files and
changes as text, and the checks run by themselves after each answer. That needs fewer calls, and code is never inside JSON.
Another call decides about an example that the writer disputes. Real calls, one each:

| Request | Before | Now |
|---|---|---|
| Average of the four | 7.3 calls, $0.0318, 164 s | |
| `api_freight` | | 3 calls, $0.0070, 38 s |
| `api_invoice`, wrong before | | 3 calls, $0.0079, 46 s |
| `api_change_insurance` | | 3 calls, $0.0044, 21 s |
| `api_free_slots` | | 4 calls, $0.0181, 176 s. It stopped because of a bug of ours. The same code passes after the fix |

**Flow** (`Blackboex.FlowAgent.Proof`): build, understand, prove. The examples come *after* the flow, and not before: a question in the
chat still costs one call, and who writes them knows the real fields and the steps that reach the outside. That
call never sees how the flow works. Nobody judges a dispute: the model corrects the flow or explains it, and the person reads why.

After **Accept**, the examples that passed stay as cases of **Quality** (`Proof.cases/1`), and the review shows them before.

**Playground** (`Playgrounds.Executor.rehearse/1`): one call as before. Code that names no address, flow, API, table or env var runs
before the proposal, and the model corrects an error. It costs a call only when the code stops.

## The harder requests

On 2027-01-02, `deepseek-v4-flash`, one request at a time and once each. All were right at the first try, with nothing changed between them:

| Request | Calls | Tokens | Cost | Time |
|---|---|---|---|---|
| `flow_open_return`, in the words of a shop | 3 | 39,262 | $0.0098 | 68 s |
| `flow_long_order`, a table, an address and an approval | 3 | 60,086 | $0.0197 | 139 s |
| `flow_reserve_stock`, changes a table | 2 | 19,692 | $0.0044 | 35 s |
| `flow_large_change`, four changes at once | 2 | 30,111 | $0.0105 | 80 s |
| `api_free_slots`, which stopped before | 4 | 29,970 | $0.0102 | 93 s |
| `api_open_rental`, in the words of a shop | 4 | 28,307 | $0.0092 | 83 s |
| `api_points_table`, reads a table | 3 | 21,814 | $0.0086 | 100 s |
| `api_large_change`, more than one file | 3 | 28,650 | $0.0125 | 141 s |
| `playground_messy_text`, numbers of Europe | 1 | 4,430 | $0.0012 | 10 s |

- One try of each says that they can be right, and not how often.
- Most of the time is one call that thinks: up to 78 s. It is the price of a model that is right in a long request.
- The checks do not see everything. The code of the playground was right, with its variables in Spanish. We read each result too.

## Order

- [x] 1. The set of requests, and the numbers of today
- [x] 1b. Harder requests: open ones, long flows, large changes, tables. See [the numbers](#the-harder-requests)
- [x] 2. The cycle and its limits, tested with a fake provider. Without tools
- [x] 3. API, written as text
- [x] 4. Flow: examples, and run them
- [x] 5. Playground: run it when it reaches nothing outside
- [x] 6. Remove the old pipelines, their prompts and their tests
- [x] 7. Proposal with examples and assumptions, guide, `AGENTS.md` and changelog
- [x] 8. Go back to the [script](llm-real-tests.md), from front 1. All the fronts are closed

## Sources

1. [Revisit Self-Debugging with Self-Generated Tests](https://arxiv.org/html/2501.12793v1): with its own tests, GPT-4o went from
   92.1 to 89.0 in HumanEval, and Claude 3.5 Sonnet from 94.5 to 87.2. With right tests, GPT-4o went to 94.5.
   Only 59% of the sets of tests of GPT-4o had no mistake. To see the values while the code runs helped in most cases, not in all.
2. [LLMs are bad at returning code in JSON](https://aider.chat/2024/08/14/code-in-json.html)
3. [Building effective agents](https://www.anthropic.com/engineering/building-effective-agents) and
   [Writing tools for agents](https://www.anthropic.com/engineering/writing-tools-for-agents)
4. [Diff-XYZ](https://arxiv.org/html/2510.12487v2): to write a change, GPT-4.1 was right in 95% with search and replace and in 81% with a unified diff
5. [Harness design for long-running apps](https://www.anthropic.com/engineering/harness-design-long-running-apps): who builds and who judges are
   separate, and each part of a harness must be tested again when models get better
6. [Chat2Workflow](https://arxiv.org/html/2604.19667v2): the closest to our flows. The best model made a valid workflow in 80% of the cases,
   and one that does what was asked in 60%. Checks with new tries gave about 5 points more
7. [Thinking mode of DeepSeek](https://api-docs.deepseek.com/guides/thinking_mode): with tools, the reasoning must go back in each call. ReqLLM sends it

[On the risk of coding before testing](https://arxiv.org/pdf/2607.05139) is about problem 1. We read only its abstract, so no number here
comes from it.
