A playground runs a few lines of Elixir and shows the result. Use it to try an idea before it goes into a flow or an API.

## Try it

1. Open [Calling a Project Flow]({{playground:call_echo_flow}}) and choose **Run**. The code calls a flow of this project.
2. Change the message and run it again. The history on the side has every run.

## Create one

Open [Playgrounds]({{screen:/playgrounds}}) and choose **New playground**. With **Describe it**, AI writes the code. The list shows the first lines of each one, and how the last run went.

## Learn Elixir

The [examples]({{page:examples}}) teach the language of the steps and of the APIs in small parts. Start with [Enum]({{playground:enum_basics}}), [the pipe]({{playground:pipe_operator}}) and [pattern matching]({{playground:pattern_matching}}).

## What you can use

- The modules for lists, maps, texts, numbers and dates, `Decimal` for money, and `Jason` for JSON.
- The [tables]({{page:tables}}) of the project, with `table_find` and the others, as in an API. See [Adding the Expenses]({{playground:read_table}}).
- `env`, with the [env vars]({{page:env_vars}}) of the project. See [Project Env Vars]({{playground:read_env_vars}}).
- `Blackboex.Playgrounds.Http`, to call an address on the internet, and not in the private network of the server. See [HTTP GET]({{playground:http_get}}).
- `Blackboex.Playgrounds.Api`, to call the flows and the APIs of the project, by the name in their address.

```elixir
alias Blackboex.Playgrounds.Http

{:ok, response} = Http.get("https://example.com")
IO.puts(response.status)
```

```elixir
alias Blackboex.Playgrounds.Api

# A flow needs no key, and gives what its End step answers.
# An API that requires a key gets it from an env var
{:ok, order} = Api.call_flow("new-order", %{"name" => "Ana"})
{:ok, price} = Api.call_api("freight", %{"weight" => 3}, env["FREIGHT_KEY"])
```

## Limits

A run takes at most 15 seconds and makes at most 5 calls to other addresses. It cannot read files or reach your private network. You can run 10 times in a minute.

When the code fails, the output says the line, and shows what the code printed before.

## Ask the AI

The chat of the editor writes the code, and answers questions about it without a change. It knows the tables, the flows, the APIs and the names of the env vars of the project, and how your last run ended: when it fails, write *repair it*. You see the lines that change before you accept them. Then the old one goes to the history.

## Go back

The history keeps the code of each run, and the code from before each change of the AI. Choose one and press **Restore this code**: it goes back to the editor, and **Save** or **Run** keeps it.
