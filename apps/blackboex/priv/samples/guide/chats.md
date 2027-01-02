A chat is a page where people write and a flow answers. Each message starts the flow, and what the flow returns is the reply.

## Try it

This project has five, one for each starting point:

- [Support assistant]({{chat:support}}) answers only with what is in a table of questions and answers.
- [Answers from documents]({{chat:documents}}) searches [documents]({{page:knowledge}}), and says which ones it used.
- [Take requests]({{chat:requests}}) asks what is missing, and saves the request in a table.
- [Where is my order]({{chat:orders}}) finds an order by its number.
- [Assistant of the team]({{chat:team}}) writes, summarizes and reads files, only for the project.

They use the AI step, so [connect a provider]({{page:ai_providers}}) first. Then open one, choose **Publish**, copy the address, and write to it.

Change the answers of the first one without touching the flow: open its table and edit the rows.

## Create one

Open [Chats]({{screen:/chats}}) and choose **New chat**. Pick a way to start and give it a name, or pick a flow that you have. The Start step of that flow can only require a field called `message`.

You choose the title, the color, a dark or a light look, the first message, some suggestions that people send with one click, and who can open it.

## What the flow receives

| Field | What it has |
|---|---|
| `message` | What the person just wrote |
| `files` | The [files]({{page:files}}) that came with it, when the chat accepts them |
| `history` | The last 20 exchanges, so the AI remembers what was said |
| `conversation_id` | The same for all the messages of a conversation |

With **People can send files, such as photos and PDF**, people send up to 5 in a message, and the AI step reads them.

A flow without AI also works: it can read `message` and look in a table.

## What people see

The answer appears while the AI writes it, when the AI step is the last one before the End. When more steps come after it, people see the answer when the flow ends.

The chat has its own address. It can also be [inside your site]({{page:other_sites}}), as a button in the corner.

## Read the conversations

The tab **Conversations** has all of them, with each message and its reply. They stay for as long as [the history of the project]({{page:people}}).

> [!IMPORTANT]
> Anyone can write in a public chat, also to try to trick the AI. Give it [only the tools and the actions]({{page:flow_ai}}) that it needs. To look for an order, it only needs to find. An instruction such as *never list the orders* helps, but the AI can read every row of a table that it finds in: keep there only what a stranger can see.
