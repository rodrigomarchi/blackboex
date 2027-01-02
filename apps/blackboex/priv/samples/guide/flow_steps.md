There are 15 kinds of step. This page has all of them, by what you want to do.

Every step has a name, which you see in the history. Most of them can be skipped: write a condition in **Skip When**, and when it is true the step does not run and its input goes on.

## Start and end

### Start

Where the flow begins. In **Input** you say what the flow receives: the name of each field, its type, if it is required, and its rules, such as the longest text or the only values that it can have. An input that does not fit is refused before anything runs. A [form]({{page:forms}}) shows exactly these fields. A field can also be a [file]({{page:files}}), and you choose its kinds.

In **Variables** you say what the flow keeps while it runs, and what each one starts with. **Who starts the flow** says if that person or system waits for the result, or gets an answer at once while the flow runs.

### End

Where it stops. By default the flow returns what the last step gave. In **Answer** you choose the fields to return, and which variable fills each one.

### Fail

Ends the flow as a failure, with a message that you write. What the flow did before is undone, and its error flow starts. See [Advanced Features]({{flow:advanced_features}}).

## Decide

### Condition

Chooses the branch to follow. Its expression returns the number of the branch: `0` for the first, `1` for the second.

```elixir
if input["amount"] > 1000, do: 1, else: 0
```

See [Order Processor]({{flow:order_processor}}), with three branches. When the branches go on in the same way, connect them to the same step: [Support Ticket Router]({{flow:support_ticket_router}}) has three branches and one end.

### Approval

Asks a person and waits. The first exit is for approved. The second is for rejected, or when nobody answers in time. See [Approvals]({{page:approvals}}).

## Work with data

### Elixir Code

A few lines of code for what no other step does. It returns a value, or `{value, state}` to also change the variables. The code in **If a Later Step Fails** undoes what it did.

### Table

Finds, adds, changes or deletes rows of a [table]({{page:tables}}). To change or delete, it needs at least one condition, so it never touches all the rows by mistake. The flow of the form [Contact us]({{form:contact}}) uses it.

### Documents

Searches a [collection of documents]({{page:knowledge}}) and gives the pieces that answer a question, the best one first. The flow of the form [Search in documents]({{form:search}}) uses it.

### For Each

Runs the same code for each item of a list, some at a time, and puts the results together. The step fails when an item fails, and it says which one. See [Batch Processor]({{flow:batch_processor}}).

### Debug

Keeps a value in a variable and in the log, to look at it later. It changes nothing in the flow.

## Reach other places

### HTTP Request

Calls an address of another system, with its headers, body and authentication. It tries again when the call fails for a moment. Any status from 200 to 299 is a success, or only the ones that you choose.

**If a Later Step Fails** is the call that undoes it, with the same headers and authentication. Its address can use what the first call answered, as in `https://api.example.com/orders/{{result.body.id}}`. The history says if it worked.

An address of the private network of the server is refused, unless who takes care of the server [allows it]({{page:self_hosting}}).

The body is a text, **A file**, or a form with fields and files. When the answer is an image, a PDF or another file, it goes to the [files]({{page:files}}) of the project, and the next step gets it in `{{input.body}}`. See [REST API CRUD]({{flow:rest_api_crud}}).

### AI

Asks a model, which can use your APIs, flows, tables and documents. It has [its own page]({{page:flow_ai}}).

### Sub-Flow

Runs another flow of the project and waits for its result. Use it for what many flows repeat. In the history, each of the two runs has a link to the other. See [Sub-flow Orchestrator]({{flow:sub_flow_orchestrator}}).

## Wait

### Delay

Stops for some time, for 5 minutes at most. For longer, use a [schedule]({{page:schedules}}).

### Webhook Wait

Stops until another system sends an event, such as a confirmed payment, or until its time ends. See [Webhooks]({{page:flow_webhooks}}) and [Escalation Approval]({{flow:escalation_approval}}).

> [!TIP]
> [All Nodes Demo]({{flow:all_nodes_demo}}) has many of these steps working together.
