# Blackboex and n8n: analysis and product direction

> **Date:** 2026-12-29.
> **Status:** the first delivery is done (see "Deliveries"). The rest is a proposal.
> **Sources:** the Blackboex column comes from reading the code. The n8n one mixes documentation,
> searches and general knowledge. Check the n8n facts before publishing any comparison.

## Summary

Blackboex already has the base of an automation platform. It is ahead of n8n in turning text into
an API, in how many kinds of things its AI builds, and in the license. It already runs automations
without anybody watching. It still needs AI agents inside flows, and better debugging.

Proposed positioning:

> **Describe the process; the AI builds it, runs it and repairs it, on your server.**

## Decision: connectors are out of focus

We will not compete on the number of integrations with other systems. The AI writes an integration
easily, so that is no longer what sets a product apart.

Inside a flow, only the `http_request` node reaches the network, and that will not change. There is
one place to protect, and each call appears in the history. An integration is a set of nodes.

## Side by side

| Area | Blackboex today | n8n | Ahead |
|---|---|---|---|
| Visual editor | Drag and drop, 11 node types, with sub-flow, for-each and condition | More mature: pinned data, running one node, dragging fields | n8n |
| Triggers | Webhook, manual and schedules with a time zone | Cron, webhook, form, chat, email | n8n |
| Code | Elixir in a sandbox | JavaScript and Python | n8n, by audience |
| AI that builds | Flows, APIs, pages and playgrounds, with a plan to approve | Workflows | **Blackboex** |
| AI inside a flow | Only over HTTP | Agent with tools, memory, RAG and MCP | n8n |
| Creating APIs | Text becomes an API with tests, OpenAPI, versions, keys and metrics | Webhook with a response | **Blackboex** |
| Data | State while a flow runs | Internal tables, files and binaries | n8n |
| Operation | History of each node, error flow, continues after a deploy | Also runs again and has versions | n8n |
| Templates | 28 of flows and 19 of APIs | Thousands, from the community | n8n |
| Pages and playgrounds | Part of the project | No direct equivalent | **Blackboex** |
| Teams | Organizations, projects and roles, all free | More features, but SSO and environments are paid | Tie |
| License | MIT | Restricts white-label and paid hosting | **Blackboex** |

## What changes because it is Elixir

- **For:** the BEAM is good at many flows at once, long connections, real time and supervised
  agents. Oban uses Postgres, so the queue does not need Redis, as it does in n8n.
- **Against:** few people write Elixir, and we do not have the npm ecosystem.
- **So:** nobody should need to know Elixir to use the product. The AI writes the code, and simple
  expressions cover the everyday cases.

## What to build

| # | Feature | What it includes |
|---|---|---|
| 1 | Flows that run by themselves (**done**) | Schedules, error flow, retry in HTTP, waits of days, continuing after a deploy |
| 2 | Agents inside a flow | LLM and agent nodes, structured output, human approval |
| 3 | Everything becomes a tool | Each API and flow is a tool of the agents, and is exposed over MCP |
| 4 | Debug and evolve | Run one node, run again from a point, compare versions, "fix with AI" |
| 5 | Data | Tables in each project, used by flows, APIs and agents; files |
| 6 | Interfaces for people | Forms, chat and approval pages that can be published |

## Where we can take the lead

1. **Automation that repairs itself.** The flow fails, the AI reads the input and the error,
   proposes a fix, tests it with the real data and asks for approval. The history, the agents and
   the approval of plans already exist. This is the strongest bet.
2. **One request, a whole system.** "I want a refund process" creates the table, the form, the
   flow, the API and the documentation. Flows, APIs and pages exist; tables and forms do not.
3. **Agents that live long.** Each agent can be a supervised process, with live streaming. Its
   state has to stay in Postgres to survive a restart.

## Deliveries

**1. Flows that run by themselves (2026-12-29).** Reactor gave way to our own executor, which saves
each node and continues from there after a deploy. On top of it:

- **Schedules** have their own page in each project: what runs in the next 24 hours, the last runs
  of each schedule, and a form with clicks in place of cron. A flow can have many, each with its
  time zone and input. A time that was missed while the server was down runs when it is back, once.
- **Error flow:** each flow can name another one that runs when it fails, and that gets the error,
  the input and the node that failed.

Only the HTTP node retries: the others do not reach the network, so trying again gives the same
result.

## Proposed order

1. ~~**Run for real:** schedules, retry and error flow.~~ Done.
2. **Agents:** LLM and agent nodes, with APIs and flows as tools. It changes how people see the
   product.
3. **Repair:** running again, versions and "fix with AI".
4. **Whole system:** tables, forms and chat.

## Open questions

- Which secrets can code read, and how do we keep them out of the history?
- Would the language of simple expressions be a subset of Elixir, or our own?
- Does "fix with AI" always ask for approval, or can it act alone in some cases?
- Do the tables of a project live in JSONB or in real Postgres tables?

## Next step

Design the second delivery: the LLM node and the agent node, with APIs and flows as tools.

## n8n references

- [Repository](https://github.com/n8n-io/n8n)
- [Community edition features](https://docs.n8n.io/deploy/host-n8n/community-edition-features/)
- [License FAQ](https://docs.n8n.io/n8n-community-license/community-license/license-faq)
