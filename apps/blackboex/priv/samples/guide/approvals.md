Some things need a person: a refund, a purchase, a message to a customer. The flow prepares everything, waits, and continues with the decision.

## Try it

Open [Approvals]({{screen:/approvals}}). A request to buy two monitors waits for you. It came from the form [Request with approval]({{form:request}}). Add a note if you want, and choose **Approve** or **Reject**.

Then open the table Requests in [Tables]({{screen:/tables}}): the status is what you decided.

## What asks for a decision

### A step of the flow

The step Approval has a **Question**, the **Details** that the person needs, and how many hours it waits. It has two exits: approved, and rejected or late.

After it, `state["approval"]` has the decision, the note and who decided, so the next steps can use them.

### A tool of the AI

In the AI step, mark **Ask a person first** in a tool. The AI decides what to do, and a person sees the exact values before it happens. A refusal goes back to the AI with the note.

## Good to know

- A number next to Approvals in the menu says how many wait.
- Only one person decides each one, even when two try at the same time.
- While it waits, the flow uses nothing, and it survives a restart.
- Everyone who can change flows in the project can decide. See [Projects and people]({{page:people}}).

## More examples

- [Approval Workflow]({{flow:approval_workflow}}) approves small amounts by itself, and asks about the others.
- [Support Assistant]({{flow:support_assistant}}) has a reply of the AI that a person checks.
- [Escalation Approval]({{flow:escalation_approval}}) lets another system decide, with a webhook.
