You describe an endpoint in your own words. The AI writes the code, the tests and the documentation, and you publish it as an address that other systems call.

## Try it

1. Open [Product Catalog]({{api:product-catalog}}), or any of the [examples]({{page:examples}}).
2. In the tab **Run**, send the request that comes ready, and see the answer.
3. In the tab **Chat**, see its files: the code, what it accepts and returns, the tests and the documentation.

## Create one

Open [APIs]({{screen:/apis}}) and choose **New API**. With **Describe it**, AI writes the first version. You can also start from one that already works, or from **Empty API**.

The list shows the address of each API, an example of its answer, and how many calls it had in the last 14 days.

A good description says what comes in, what goes out, and what is an error:

```text
Receives a birth date and a country. Returns the age and if the person is an
adult in that country. A date in the future is an error.
```

The AI writes the code, compiles it, runs the tests and repairs what fails. Then you review it, and **Accept** or **Reject**. To change something later, ask in the same chat. See [Build with AI]({{page:ai_agents}}).

## The tabs of the editor

| Tab | What it has |
|---|---|
| **Chat** | The files, and the AI that changes them |
| **Validation** | If the code compiles, its style, and the tests |
| **Run** | Send a request and see the answer |
| **Metrics** | Calls, errors and times |
| **Publish** | Versions, address, keys and documentation |
| **Info** | Name, description, and the button to archive |

## What the code can use

- The [tables]({{page:tables}}) of the project, with `table_find` and the others.
- The [env vars]({{page:env_vars}}), with `env("NAME")`.
- The modules of Elixir for texts, numbers, dates, lists and JSON.

The code runs isolated from the server: no files, no processes, and a limit of time and memory. To call other systems, use a [flow]({{page:flows}}).

## Next

[Publish and call an API]({{page:api_test_publish}})
