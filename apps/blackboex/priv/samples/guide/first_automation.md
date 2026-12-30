A person asks for something, the request goes into a table, and somebody decides. This automation already works in this project, so first you use it, and then you see how it is made.

## 1. Send a request

1. Open the form [Request with approval]({{form:request}}). On the right you see how it looks to people.
2. Copy its address and open it in another tab.
3. Fill it in and send it.

## 2. Decide

Open [Approvals]({{screen:/approvals}}). Your request waits there, next to one that came with the example. Write a note if you want, and choose **Approve** or **Reject**.

## 3. See what happened

- [Tables]({{screen:/tables}}) has a table called Requests. Your request is there, and its status is what you decided.
- In the form, the tab **Answers** shows who sent what, and how each one ended.

## 4. See how it is made

In the form, follow the link to its flow. It has five steps:

```mermaid
flowchart LR
  a[Form] --> b[Save in Requests]
  b --> c{Decide}
  c -->|Approved| d[Mark as Approved]
  c -->|Rejected| e[Mark as Rejected]
```

Click a step to see its settings. Open **History** to see each run, with what every step received and returned.

## 5. Make it yours

- Add a field to the first step, for example a date. The form shows it at once.
- Add a step after the approval that calls another system. [Every step of a flow]({{page:flow_steps}}) shows what exists.
- Or start again in your own project: open [Forms]({{screen:/forms}}), choose **New form**, and pick the same starting point.

> [!TIP]
> When an AI provider is connected, you can ask for the change instead: open the flow, choose **Agent**, and write what you want.
