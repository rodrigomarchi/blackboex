The AI step reads what the flow has, does what you ask in **Instructions**, and gives its answer to the next step. It needs a [connected provider]({{page:ai_providers}}).

## Try it

Open [Support Assistant]({{flow:support_assistant}}). The AI reads the message of a customer and writes a reply, and a person approves it. Choose **Run** and send:

```json
{"customer": "Ana", "message": "My order arrived broken. What do I do?"}
```

Then decide in [Approvals]({{screen:/approvals}}).

## Give it tools

Without tools, the step is one question and one answer. With tools, the AI decides which ones to use, with which values, and in which order:

- An API of the project
- Another flow
- A [table]({{page:tables}}). You choose what the AI can do there. At first it can only find rows
- A [collection of documents]({{page:knowledge}}). The AI searches it, and in a chat it says which documents it used

For each tool that can change something you can mark **Ask a person first**. The AI prepares the call, and waits in [Approvals]({{page:approvals}}) until somebody decides. When the person refuses, the AI reads the note and can try another way.

> [!IMPORTANT]
> Give only what the task needs. In a public chat, anyone can write to your AI.

## Choose the answer

**Format of the answer** can be a text, or fields with names and types. With fields, the next steps read them like any other data: a priority for a condition, an amount for a table.

## Let it read files

The step reads the [files]({{page:files}}) of its input, and the ones that the instructions name, such as `{{state.contract}}`: images, PDF files and texts, at most 10. In a chat it also reads the ones of the messages before.

Open [Invoice Reader]({{flow:invoice_reader}}) to try it with the invoice that is in [Files]({{screen:/files}}). The model has to be able to read images and PDF files, and most of the new ones can.

## Limits and cost

**Maximum Turns** is how many times the AI can think and call tools before it stops. Each turn is a call to your provider, with your key. A flow can also have a [limit of dollars for each month]({{page:ai_spending}}).

In **History**, open the step to see each turn: what it asked, which tool it used, and what came back. When the server restarts, the step continues after the last turn that ended.

## Is the answer good?

Before you change the instructions or the model, [write some tests]({{page:flow_quality}}). They try the same messages on each version, and say what got better and what got worse.
