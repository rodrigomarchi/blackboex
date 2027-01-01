A flow is rarely alone: it writes in a table, calls another flow, and its AI uses an API. A copy takes all of it, so it works where it arrives. Before anything happens, you see what will be created, what changes and what is missing.

Open a flow and choose **Copy** in the menu **More**.

## Try it

1. Open [Sub-flow Orchestrator]({{flow:sub_flow_orchestrator}}) and choose **Copy**, then **To another project**.
2. Choose a project. The list has three flows: this one, and the two that it uses.
3. Choose **Send**, and open it there.
4. Come back, change a step here, save, and choose **Copy** again. Now the list says that one flow changes, and shows which lines.

[Webhook Idempotent]({{flow:webhook_idempotent}}) shows the same with a table: it arrives with its columns and without rows.

## Three places

| Where | What it is for |
|---|---|
| In this project | Start another flow from one that works. The copy uses the same tables, documents and APIs |
| To another project | Build and test in one project, and then send it to the one that people use |
| To a file | Keep it in your repository, or give it to another installation of Blackboex |

To bring a file, open [Flows]({{screen:/flows}}), choose **New flow** and then **From a file**.

## Send it again

A flow keeps its address when it goes to another project, so Blackboex finds it there the next time and changes it, instead of making another one. The flow there gets a new version, and **Versions** goes back to the one before.

- The name, the schedules, the forms and the limits that it has there do not change.
- A table only gets the columns that are missing. Its rows stay.
- When a column has another type there, nothing is sent and you see which one.
- The code of an API is replaced, after a check that it compiles.
- A flow that was active is still active, with its new steps.

> [!WARNING]
> A change that somebody made directly in the other project is replaced by yours. The list shows it before you send.

## What stays

| It goes | It stays |
|---|---|
| Steps, sub-flows, and the flow that runs after a failure | History, schedules, forms and chats |
| Tables with their columns | Rows |
| Collections with their language | Documents, and the provider of the search by meaning |
| APIs with their code | Keys of the API, and if it is public |
| The names of the [environment variables]({{page:env_vars}}) | Their values |

## Secrets

A secret never goes. When a token is written in the authentication, in a header or in the address of an HTTP step, the copy has a variable with the name of the step instead, such as `CALL_CRM_TOKEN`. The project that receives it says which variables it needs, with a link to write them.

> [!TIP]
> Use variables for everything that is different in each project, such as the address of a test server. Then the same flow works in both, and sending it again never mixes them.
