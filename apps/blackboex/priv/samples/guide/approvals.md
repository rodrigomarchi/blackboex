Some things need a person: a refund, a purchase, a message to a customer. The flow prepares everything, waits, and continues with the decision.

## Try it

Open [Approvals]({{screen:/approvals}}). Two things wait. One is a request to buy two monitors. It came from the form [Request with approval]({{form:request}}). Add a note if you want, and choose **Approve** or **Reject**.

Then open the table Requests in [Tables]({{screen:/tables}}): the status is what you decided.

The other is a quote for a customer. It has a link: open it in a private window of your browser, and decide as the customer, without an account.

## What asks for a decision

### A step of the flow

The step Approval has a **Question**, the **Details** that the person needs, and how many hours it waits. It has two exits: approved, and rejected or late.

After it, `state["approval"]` has the decision, the note and who decided, so the next steps can use them.

### A tool of the AI

In the AI step, mark **Ask a person first** in a tool. The AI decides what to do, and a person sees the exact values before it happens. For a table, that is how many rows change, what they have now and what they will have. A refusal goes back to the AI with the note.

## A person without an account

A customer, a supplier or a new hire can decide too. In the step Approval, find **A person without an account can decide** and choose the flow that sends the link.

```mermaid
flowchart LR
  Ask[Approval] -->|title, message, link| Send[Flow that sends it]
  Send -->|email, chat, SMS| Person
  Person -->|decides in the page| Ask
```

That flow receives `title`, `message`, `link`, `expires_at`, and the data of the step in `input`, where it finds who to write to. Send it with an HTTP step to the service that you already use.

- The page shows the question and the details, and nothing else of the flow. To show a file, write `{{input.invoice.link}}` in the details.
- The person writes their name, and it goes to `state["approval"]["decided_by"]`.
- The link takes one decision. It stops after the hours of the step, or after 72 hours.
- Who has the link can decide, so send it only to the right person. The team can still decide in Approvals.
- When the flow that sends the link fails, this one fails too, so you know that nobody was asked.

## Good to know

- A number next to Approvals in the menu says how many wait.
- Only one person decides each one, even when two try at the same time.
- While it waits, the flow uses nothing, and it survives a restart.
- Everyone who can change flows in the project can decide. See [Projects and people]({{page:people}}).

## More examples

- [Approval Workflow]({{flow:approval_workflow}}) approves small amounts by itself, and asks about the others.
- [Support Assistant]({{flow:support_assistant}}) has a reply of the AI that a person checks.
- [Quote for a Customer]({{flow:quote_approval}}) asks a customer, with a link.
- [Escalation Approval]({{flow:escalation_approval}}) lets another system decide, with a webhook.
