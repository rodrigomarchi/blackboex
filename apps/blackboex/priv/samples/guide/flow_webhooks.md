Each flow has an address. When another system sends JSON to it, the flow starts with that JSON as its input.

## Try it

1. Open [Echo Transform]({{flow:echo_transform}}) and choose **Automation**. The address is there, and **Show** opens its secret.
2. Send something to it:

```bash
curl -X POST "http://localhost:4010/webhooks/flows/ORGANIZATION/PROJECT/FLOW" \
  -H "authorization: Bearer SECRET" \
  -H "content-type: application/json" \
  -d '{"message": "Hello"}'
```

The answer has what the flow returned. The flow must be active.

## The secret

Only who has the secret of the flow can start it. There are two ways to use it, and you do not need to choose one:

- Your own system sends it in the header `authorization`, as above.
- A service that signs its webhooks uses it to sign each request. Blackboex knows the signatures of GitHub, Stripe, Shopify, Slack, and every service that follows Standard Webhooks.

When the service asks for a secret, copy the one of the flow. When it gives you one, write it in the flow and choose **Save the secret**. **Create another** makes the one before stop working at once.

## Send files

To send [files]({{page:files}}), send a form instead of JSON. The names are the ones of the Start step:

```bash
curl -X POST "http://localhost:4010/webhooks/flows/ORGANIZATION/PROJECT/FLOW" \
  -H "authorization: Bearer SECRET" \
  -F "title=Taxi" \
  -F "receipt=@receipt.jpg"
```

Each text becomes the type that its field has. A form with files cannot be signed: it always needs the secret in the header. All of it together can have 25 MB.

A form without files (`application/x-www-form-urlencoded`) works too. And when the JSON is a list, the flow receives it in `items`.

## The answers

| Code | When |
|---|---|
| 200 | It ended, and the answer has the result. Or it waits, and the answer says so |
| 202 | It is still running. `status_url` says where to ask |
| 400 | The body is not what its `content-type` says, such as JSON with a mistake |
| 401 | The secret or the signature is missing, or is wrong |
| 404 | No flow has this address. Or the run does not wait for this event: it is late, or came twice |
| 405 | Somebody opened the address in a browser. It only works with a POST |
| 413 | More than 1 MB of JSON, or more than 25 MB of files |
| 415 | JSON without the header `content-type: application/json` |
| 422 | The flow is not active, the input does not fit, or the flow failed |
| 429 | More than 300 calls in a minute. `retry-after` says how many seconds to wait |

To receive 202 at once, in the Start step, choose that who starts the flow **Gets an answer at once**. Then ask `status_url` until it ends.

## Read the headers

Some systems say in a header what happened. The flow has them in its variables, with names in lowercase:

| Where | How |
|---|---|
| A text | `{{state.request.headers.x-github-event}}` |
| Code | `state["request"]["headers"]["x-github-event"]` |
| The address, after the `?` | `state["request"]["query"]` |

## Wait for another system

The step Webhook Wait stops the flow until an event arrives. Each run has an address for it. Whoever sends JSON there continues the flow, without the secret, and the next step receives that JSON.

There are three ways to get this address:

- The flow gives it to the other system in a step before the wait, as `{{state.resume_url}}/EVENT`. **Webhook Wait** shows the whole text, ready to copy.
- The answer of the call that started the flow, or its `status_url`, has it in `resume_url`.
- In **History**, a run that waits shows it, with the event and the time limit.

When the event does not come before the **Time Limit**, the flow continues with `{"timed_out": true}`.

```mermaid
sequenceDiagram
  participant A as Your system
  participant F as Flow
  A->>F: start
  F-->>A: halted, resume_url
  Note over F: waits, even for days
  A->>F: POST resume_url
  F-->>A: result
```

[Human Approval with Timeout + Reminder]({{flow:approval_with_timeout}}) sends the address to who decides. [Escalation Approval]({{flow:escalation_approval}}) gives it in its answer.

## Real cases

- [Webhook Idempotent]({{flow:webhook_idempotent}}) reads the id of an event in a header, keeps it in the table Processed events, and ignores one that comes twice.
- [GitHub CI Responder]({{flow:github_ci_responder}}) does something different for each kind of event.
