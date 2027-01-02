# AGENTS.md — Interfaces Context

The pages where people start a flow, without knowing that it exists. Facade:
`Blackboex.Interfaces` (`interfaces.ex`).

| Module | Role |
|--------|------|
| `Interface` | Table `interfaces`: `flow_id`, `kind` (`form` or `chat`), `token`, `title`, `description`, `color`, `look` (`dark` or `light`), `access`, `hourly_limit`, `published`, `sites` (the other sites that can show it), and what is only of a form or of a chat. A flow has one of each kind |
| `FormField` | Embedded: how a field looks (`label`, `type`, `help`, `hidden`). Its rules come from the flow |
| `FormFields` | Start step → fields of the form, and values of a person → input of the flow |
| `Entry` | The door: open, allowed, limit. `start/3` is the only way to start a flow from a page |
| `Conversations` | A chat: messages, history, and the list for the project |
| `Result` | How an execution is, for the person who started it |
| `Starters` | Pages that come ready: creates a table or a collection of documents, a flow that uses it, and the page, from the `plan/1` of `FormStarters` or `ChatStarters` |
| `InterfaceQueries` | Queries |

## Public API

| Function | Returns | Description |
|----------|---------|-------------|
| `list(project_id, kind)`, `get(project_id, kind, id)` | `[Interface.t()]`, `Interface.t() \| nil` | With the flow. Never one of another project |
| `for_flow(flow_id, kind)` | `Interface.t() \| nil` | |
| `change(interface, attrs)`, `update(interface, attrs)`, `delete(interface)` | changeset, `{:ok, _} \| {:error, changeset}` | |
| `create(flow, kind, attrs)` | `{:ok, interface} \| {:error, changeset}` | Returns the one that the flow already has |
| `publish(interface)`, `unpublish(interface)` | `{:ok, interface} \| {:error, reason}` | `publish` also activates the flow. A text says why the flow cannot run |
| `missing_ai?(interface)` | `boolean` | The flow has an AI step and the project has no provider |
| `tables(interface)` | `[{table, rows}]` | What its flow uses, in a table step or as a tool of the AI |
| `collections(interface)` | `[{collection, documents}]` | The same, for documents |
| `starters(kind)`, `create_from_starter(project, user, kind, id, flow_attrs \\ %{})` | `[map]`, `{:ok, interface} \| {:error, _}` | `flow_attrs[:name]` names the flow and the page |
| `fields(form)` | `[FormField.t()]` | What the Start step has now, with the saved looks |
| `get_by_token(token, kinds \\\\ all)` | `Interface.t() \| nil` | For the public page: with flow, project and organization |
| `shows_in?(interface, origin)` | `boolean` | Whether another site, such as `https://shop.example`, can show it |
| `follow_answer(turn_id)`, `unfinished_answer(text)` | `:ok`, text | Receives `{:writing, turn_id, text}` while the AI writes: all the text until now, to clean before it is shown. At the end, `{:answered, turn_id}` |
| `open?(interface)`, `allowed?(interface, user)` | `boolean` | Published with an active flow; who can see it |
| `submit(form, values, user)` | `{:ok, %{execution_id: _}} \| {:error, :closed \| :limit \| {:fields, errors}}` | Starts the flow |
| `result(interface, execution_id)` | `:running \| :waiting \| :failed \| {:done, output}` | For who sent it. `nil` when the page did not start it |
| `result_text(output)` | `String.t() \| nil` | The text to read, or `nil` when it is data |
| `input_fields(flow, input)` | `{[FormField.t()], values}` | The fields of a flow without a form, and what an input has in them, as a person types it. A value that its field would lose gets another type |
| `build_input(flow, fields, values)` | `{:ok, input} \| {:error, %{name => text}}` | The input, from what a person wrote in these fields |
| `send_message(chat, conversation_id, %{text: _, uploads: _}, user)` | `{:ok, conversation_id} \| {:error, :closed \| :limit \| :busy \| :empty \| :too_long \| :too_many_files \| {:file, text}}` | Starts the flow with a message. Files only when the chat has `accept_files`, at most `max_message_files/0`. `nil` starts a conversation |
| `turns_of(chat, conversation_id, user)`, `turns(chat, conversation_id)` | `[turn]` | Each message with its `result`. The first is for the person and hides what is not theirs |
| `list_conversations(chat, opts)`, `count_conversations(chat)` | `[summary]`, `integer` | The last to change first |
| `chat_problem(flow)`, `max_message_length()` | `String.t() \| nil`, `integer` | Why a chat cannot use the flow |
| `list_answers(interface, opts)`, `get_answer(interface, id)`, `answer_values(fields, execution)` | executions, values by name | An answer is an execution of the flow |
| `use_counts(interfaces, days)` | `%{id => %{total: _, days: _}}` | Answers, or messages |

## Rules

- The Start step is the only source of the fields. Nothing about them is copied to the form.
- `submit` checks all again with a lock: published, active flow, who it is and the limit. The page
  can be old.
- The limit counts executions in the database, so it is exact and survives a restart. A page for
  the project has no limit, and its input has `submitted_by`, the email of the person.
- A conversation is only the executions with the same `conversation_id`. The input of each one has
  `message`, `history` (the last 20 exchanges: `role` is `person` or `assistant`, and `text`) and
  `conversation_id`. Its output is the answer. One message at a time in a conversation.
- An answer that says where it comes from has numbers and `sources` in its turn. The history of the
  conversation goes to the AI without them.
- What the AI writes is only shown. The answer that counts is the output of the execution, so a page
  that lost a message still gets it.
- `sites` goes in a header, so the changeset accepts only `scheme://host[:port]`, with `*.` at the
  start of the host. A page for the project needs a login, so it is never inside another site.
- Files arrive as lists of `%Files.Upload{}`, in the values of a form or in `uploads` of a message.
  What comes from a browser is never trusted as a reference. They are saved only after all the rest
  is right. A turn and the history have them in `files`, and a message with only files has their
  names as its text.
- A chat gives nothing more, so `publish` refuses a Start step that needs another field.
- The id of a conversation is random, and who has it can read it. In a page for the project, it
  must also be of the same person.
- In a chat, the AI node knows that a person reads its answer (`chat` in the context of the node).
- Anyone can write in a public chat. Give its AI only the `actions` of a table that it needs.
- A public page never shows why a flow failed.
- The `token` has 96 random bits and never changes.
- Who may change one is checked in the web layer (`AuthorizeEvents`, `flow_update`).

**Test fixtures:** `form_fixture/1` and `chat_fixture/1` (`InterfacesFixtures`).
