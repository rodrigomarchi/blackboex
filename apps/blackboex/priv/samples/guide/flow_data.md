A step sees two things: `input`, which is what the step before returned, and `state`, the variables of the whole run.

| Name | What it is | How long it lives |
|---|---|---|
| `input` | The result of the step before. In the first step, what started the flow | Until the next step |
| `state.start` | What started the flow, such as the answers of a form | The whole run |
| `state` | The variables of the flow | The whole run |
| `env` | The [env vars]({{page:env_vars}}) of the project | Always, only to read |

## In a text

Addresses, messages, instructions of the AI and values of a table are texts. Write the value between braces:

```text
Hello {{input.customer.name}}, your order {{state.order_id}} is ready.
```

- `{{input.items.0.name}}` is the name of the first item of a list.
- `{{state.start.quantity}}` is a value that started the flow. Use it when other steps ran before this one.
- `{{input}}` is all of it, as JSON.
- `{{env.API_TOKEN}}` is an env var.
- `{{result.body.id}}` is what a call answered, only in the call that undoes it.
- `{{input.photo.name}}` is the name of a [file]({{page:files}}), and `{{input.photo.link}}` an address that anyone can open for 7 days.
- A value that does not exist becomes an empty text.
- In a body of JSON, a value with quotes or more than one line does not break it.

When a value of a table is only one of these and nothing else, it keeps its type: a number is still a number.

## In code

Conditions, code and expressions are Elixir. Data always has text keys:

```elixir
total = input["price"] * input["quantity"]
{total, Map.put(state, "total", total)}
```

The first value goes to the next step, and the second one is the new `state`. When you return only a value, `state` stays the same.

## When many steps come to one

| Before the step | `input` is |
|---|---|
| A condition or an approval chose one of the branches | The result of the branch that came, as always |
| Branches that run at the same time | The result of each one, by its step: `{{input.n3.total}}` or `input["n3"]` |

Click the step to see which case it is, and the name to write for each result. A branch that did not run is not in `input`.

In [Quote an Order]({{flow:order_quote}}), three steps look at the stock, the delivery and the discount at the same time, and Add Everything receives the three.

## Variables

Declare them in **Variables** of the Start step, with a type and what each one starts with. Some steps also write there by themselves: Start in `start`, the AI in `ai`, a table in `table`, a decision in `approval`. You change these names in the settings of the step.

> [!NOTE]
> Branches run at the same time, and each one has its own copy of `state`. What one branch writes, the other does not see. Where they join, the step sees what all of them wrote. When two of them wrote the same variable, only one value stays, so use different names.

## Try it

- [Data Pipeline]({{flow:data_pipeline}}) changes `state` in each step.
- [HTTP Enrichment]({{flow:http_enrichment}}) puts a value in the address that it calls.
