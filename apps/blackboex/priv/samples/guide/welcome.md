Blackboex runs the work that repeats: it receives a request, looks at your data, asks an AI or a person, and does the rest. You describe or draw the process, and it runs on your own server.

> [!NOTE]
> This guide is part of the product. It opens as pages of the **Examples** project, every link goes to something that you can open and run here, and it updates itself with each version.

## Which part do I need?

| You want | Use |
|---|---|
| Run some steps when something happens | A [flow]({{page:flows}}) |
| Run it every morning | A [schedule]({{page:schedules}}) |
| Let people fill in a request | A [form]({{page:forms}}) |
| Let people ask questions and get answers | A [chat]({{page:chats}}) |
| Put a form or a chat in the site that I have | [In your site]({{page:other_sites}}) |
| Have a person decide before it continues | An [approval]({{page:approvals}}) |
| Keep customers, orders or requests | A [table]({{page:tables}}) |
| Answer with what your documents say | A [collection of documents]({{page:knowledge}}) |
| Receive photos, PDF and documents | [Files]({{page:files}}) |
| Give another system an address to call | An [API]({{page:apis}}) or a [webhook]({{page:flow_webhooks}}) |
| Try a few lines of code | A [playground]({{page:playgrounds}}) |
| Write down how something works | A [page]({{page:pages_doc}}) |
| Know what needs me today | The [overview]({{page:overview}}) of the project |

## How they work together

```mermaid
flowchart LR
  form[Form] --> flow
  chat[Chat] --> flow
  schedule[Schedule] --> flow
  webhook[Webhook] --> flow
  flow[Flow] --> ai[AI]
  flow --> person[Approval]
  flow --> table[(Table)]
  flow --> api[Your APIs and other systems]
```

A flow is in the center. Everything on the left starts it, and it uses everything on the right.

## Start here

1. Follow [Your first automation]({{page:first_automation}}). It takes five minutes and needs no code and no AI.
2. [Connect an AI provider]({{page:ai_providers}}), so that the AI can build and repair things for you.
3. Create a project for your own work in [Projects]({{org:/projects}}), and leave this one to try things.

Every screen has a **Guide** link in the menu on the left. It opens the page that explains that screen.

## What happens to these examples

You can change, run and delete everything in this project. When Blackboex gets a new version, it brings the new examples and leaves alone the ones that you changed. An example that you deleted comes back with a new version. To be rid of all of them, delete the project.
