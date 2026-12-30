# Blackboex and n8n: analysis and product direction

> **Date:** 2026-12-29.
> **Status:** the first three deliveries are done (see "Deliveries"). The rest is a proposal.
> **Sources:** the Blackboex column comes from reading the code. The n8n one mixes documentation,
> searches and general knowledge. Check the n8n facts before publishing any comparison.

## Summary

Blackboex already has the base of an automation platform. It is ahead of n8n in turning text into
an API, in how many kinds of things its AI builds, and in the license. It already runs automations
without anybody watching, with AI agents that use the APIs and flows of the project and ask a person when
it matters.

Proposed positioning:

> **Describe the process; the AI builds it, runs it and repairs it, on your server.**

## Decision: connectors are out of focus

We will not compete on the number of integrations with other systems. The AI writes an integration
easily, so that is no longer what sets a product apart.

Inside a flow, only two nodes reach the network: `http_request`, and `ai`, which talks only to the
provider of the project. There are few places to protect, and each call appears in the history. An
integration is a set of nodes.

## Side by side

| Area | Blackboex today | n8n | Ahead |
|---|---|---|---|
| Visual editor | Drag and drop, 14 node types, with sub-flow, for-each and condition | More mature: pinned data, dragging fields | n8n |
| Triggers | Webhook, manual, form, chat and schedules with a time zone | Cron, webhook, form, chat, email | n8n |
| Code | Elixir in a sandbox | JavaScript and Python | n8n, by audience |
| AI that builds | Flows, APIs, pages and playgrounds, with a plan to approve | Workflows | **Blackboex** |
| AI inside a flow | Agent with APIs, flows and tables as tools, answers with fields, and approval of each tool | Agent with tools, memory, RAG and MCP | n8n, by memory, RAG and MCP |
| Creating APIs | Text becomes an API with tests, OpenAPI, versions, keys and metrics | Webhook with a response | **Blackboex** |
| Data | Tables in each project, for flows, agents and APIs | Internal tables, files and binaries | n8n |
| Operation | History of each node, error flow, continues after a deploy, runs again, versions, fix with AI | Also runs again and has versions | **Blackboex** |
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
| 2 | Agents inside a flow (**done**) | An AI node with tools, structured output, human approval |
| 3 | Everything becomes a tool | Each API and flow is a tool of the agents (**done**). MCP waits until somebody needs it |
| 4 | Debug and evolve (**done**) | Run one node, run again from a point, compare versions, "fix with AI" |
| 5 | Data | Tables in each project, used by flows, APIs and agents (**done**); files |
| 6 | Interfaces for people | Forms and chats that can be published (**done**); approval pages that can be published |

## Where we can take the lead

1. **Automation that repairs itself.** The flow fails, the AI reads the input and the error,
   proposes a fix, tests it with the real data and asks for approval. The history, the agents and
   the approval of plans already exist. This is the strongest bet.
2. **One request, a whole system.** "I want a refund process" creates the table, the form, the
   flow, the API and the documentation. All of them exist, but not yet the agent that builds them
   together.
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

Only the nodes that reach the network retry: for the others, trying again gives the same result.

**2. Agents inside a flow (2026-12-29).** Three pieces, in one delivery:

- **AI node:** one node for everything. Without tools it answers; with tools it is an agent. The
  tools are the APIs and flows of the project, and the answer is a text or an object with fields.
- **Approval:** a node that stops any flow until a person decides, and an option of each tool of an
  AI ("Ask a person first"). A flow can wait for days, and a deploy does not lose anything.
- **Approvals page:** what waits for a decision, with its data, and a count in the sidebar.

Each step of the AI is saved when it happens and appears in the history, with its cost. There is no
notice by email yet when something waits: people see it in the product.

**3. Debug and repair (2026-12-29).** From an execution that failed to a flow that works, without
leaving the editor:

- **Run again:** continues from the failure, or from any step, with the flow as it is saved now.
  What did not change keeps its result. The plan says before what runs and what calls the outside.
- **Test one step:** with the data it received in a past execution, saved or not.
- **Versions:** each change is a version, with who made it. They can be compared and restored.
- **Fix with AI:** the AI reads the error and the data, proposes a change and tests it with the
  input that failed. The test uses the saved answers, so it repeats nothing outside; when there is
  no answer, it asks first. A person always approves.

**4. Tables (2026-12-29).** Each project has its own data, that everything shares:

- **For people:** a page with the rows, search, conditions, order, and CSV files in both ways. The
  columns have types, and a change of columns converts the rows or changes nothing.
- **For flows:** a node that finds, adds, changes and deletes rows, without code.
- **For agents:** a table is a tool. The agent reads it when it needs, and a change can wait for
  the approval of a person.
- **For APIs:** the code uses the tables by name, and the AI that writes APIs knows them.

**5. Forms (2026-12-29).** People start a flow without knowing that it exists:

- **From the flow:** the fields come from its Start step, so the form and the flow never disagree.
  Each field has a label, a type and a help for people, with a preview at the side.
- **Ready to use:** contact, event, feedback and a request with approval. One click creates the
  table, the flow and the form.
- **Who opens it:** anyone with the link, with a limit in each hour, or only the project.
- **After:** a message, or the answer of the flow on the same page.
- **Answers:** one page with who sent what, and what the flow did with it.

**6. Chat (2026-12-29).** People talk with a flow, with the same pages, link and limits of a form:

- **Each message starts the flow**, with the conversation so far. What the flow gives is the reply,
  so a chat can use AI, tables, APIs, and even the approval of a person.
- **Ready to use:** support with a table of answers, taking requests, the status of an order, and an
  assistant only for the team.
- **Safe for everybody:** in each table, the AI node says what the AI can do: read, add, change or
  delete. By default it only reads, whatever a person writes.
- **For the person:** a reload goes on with the conversation, also on a phone.
- **For the project:** one page with the conversations, and from each reply to the steps of the flow.

## Proposed order

1. ~~**Run for real:** schedules, retry and error flow.~~ Done.
2. ~~**Agents:** an AI node with APIs and flows as tools, and approval by people.~~ Done.
3. ~~**Repair:** running again, versions and "fix with AI".~~ Done.
4. **Whole system** (**done**): tables, forms and chat.

## Open questions

- Which secrets can code read, and how do we keep them out of the history?
- Would the language of simple expressions be a subset of Elixir, or our own?

## Next step

Files. MCP is out for now: it has no use yet.

## n8n references

- [Repository](https://github.com/n8n-io/n8n)
- [Community edition features](https://docs.n8n.io/deploy/host-n8n/community-edition-features/)
- [License FAQ](https://docs.n8n.io/n8n-community-license/community-license/license-faq)
