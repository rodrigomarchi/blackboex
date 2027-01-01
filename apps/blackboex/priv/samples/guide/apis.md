An API is an address that other systems call, and that answers with your code. Write it yourself, or describe it and let the AI write the code, the tests and the documentation.

## Try it

1. Open [Product Catalog]({{api:product-catalog}}), or any of the [examples]({{page:examples}}).
2. In the tab **Run**, send the request that comes ready, and see the answer.
3. In the tab **Code**, see its files: the code, what it accepts and returns, the tests and the documentation.

## Create one

Open [APIs]({{screen:/apis}}) and choose **New API**. With **Describe it**, AI writes the first version. You can also start from one that already works, or from **Empty API**.

The list shows the address of each API, an example of its answer, and how many calls it had in the last 14 days.

A good description says what comes in, what goes out, and what is an error:

```text
Receives a birth date and a country. Returns the age and if the person is an
adult in that country. A date in the future is an error.
```

The AI writes examples of what the API must answer, then the code, and runs one against the other until they agree. Then you see what changes in each file, and **Accept** or **Reject**. To change something later, ask in the same chat. See [Build with AI]({{page:ai_agents}}).

## Write it yourself

In the tab **Code**, open a file on the left and write. **Save**, or Ctrl+S, compiles the code, runs the tests and makes a new version. Code that does not compile is not saved: the errors appear below it, and what was running goes on. **Discard** goes back to what is saved.

The function `handle` receives the request and returns the answer:

```elixir
def handle(params) do
  %{total: params["price"] * params["quantity"]}
end
```

When the API is published, what you save answers the calls at once.

### More than one file

The code can be in parts. The button **New file**, above the files, asks the kind and the name:

- **Code**: a module that the others call. `Price Rules` makes the file `price_rules.ex`, and the handler calls `PriceRules.total(2, 10)`. [Product Catalog]({{api:product-catalog}}) has its helpers in one.
- **Tests**: they run each time that you save. Tables start empty in each one: put the rows that they need in `setup`.
- **Document**: a text about the API.

Open a file to see the buttons that rename and delete it. Nothing is final until **Save**, which takes all the files together: a new file goes with the code that uses it, and a file that is still in use cannot go away. The handler always stays, because it answers the calls.

## The tabs of the editor

| Tab | What it has |
|---|---|
| **Code** | The files, for you to write, and the AI that changes them |
| **Validation** | If the code compiles, its style, and the tests |
| **Run** | Send a request and see the answer |
| **Metrics** | Calls, errors and times |
| **Publish** | Versions, address, keys and documentation |
| **Info** | Name, description, and the button to archive |

## What the code can use

- The [tables]({{page:tables}}) of the project, with `table_find` and the others.
- The [env vars]({{page:env_vars}}), with `env("NAME")`.
- What is wrong in a request, field by field, with `validation_errors(changeset)`.
- The modules of Elixir for texts, numbers, dates, lists and JSON.

The code runs isolated from the server: no files, no processes, and a limit of time and memory. To call other systems, or to search in [documents and pages]({{page:knowledge}}), use a [flow]({{page:flows}}).

Keep values that change, such as prices, in a table: you change them there, and the code stays as it is. When you ask the AI for something that an API cannot do, it says so and what to do in its place.

## Next

[Publish and call an API]({{page:api_test_publish}})
