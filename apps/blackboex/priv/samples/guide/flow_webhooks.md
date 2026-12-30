Each flow has an address. When another system sends JSON to it, the flow starts with that JSON as its input.

## Try it

1. Open [Echo Transform]({{flow:echo_transform}}) and copy its address from the top of the editor.
2. Send something to it:

```bash
curl -X POST "http://localhost:4010/webhooks/flows/ORGANIZATION/PROJECT/FLOW" \
  -H "content-type: application/json" \
  -d '{"message": "Hello"}'
```

The answer has what the flow returned. The flow must be active.

> [!IMPORTANT]
> Whoever knows the address can start the flow. When that matters, ask for a secret in the input, compare it with an [env var]({{page:env_vars}}) in the first step, and stop with a Fail step. Or use an [API]({{page:apis}}), which has keys.

## The answers

| Code | When |
|---|---|
| 200 | It ended, and the answer has the result. Or it waits, and the answer says so |
| 202 | It is still running. `status_url` says where to ask |
| 404 | No flow has this address |
| 422 | The flow is not active, the input does not fit, or the flow failed |

To receive 202 at once, choose the asynchronous **Execution Mode** in the Start step. Then ask `status_url` until it ends.

## Wait for another system

The step Webhook Wait stops the flow until an event arrives. The answer of the call that started it has a `resume_url`. Whoever sends JSON there continues the flow, and the next step receives that JSON.

When the event does not come before **Timeout (ms)**, the flow continues with `{"timed_out": true}`.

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

See [Escalation Approval]({{flow:escalation_approval}}) and [Human Approval with Timeout + Reminder]({{flow:approval_with_timeout}}).

## Real cases

- [Webhook Idempotent]({{flow:webhook_idempotent}}) checks a signature, and ignores an event that comes twice.
- [GitHub CI Responder]({{flow:github_ci_responder}}) does something different for each kind of event.
