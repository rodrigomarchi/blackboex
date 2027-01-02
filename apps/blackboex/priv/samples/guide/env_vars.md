An env var is a name with a value, such as the token of another system. The code has only the name. The value is saved encrypted, and the screens never show it again.

## Create one

Open [Env Vars]({{screen:/settings/env-vars}}) and choose **New Env Var**. The name has letters, numbers and underscores. To change a value, edit it. The name does not change.

## Use it

| Where | How |
|---|---|
| A text of a flow, such as a header | `{{env.API_TOKEN}}` |
| The code of a flow | `env["API_TOKEN"]` |
| An API | `env("API_TOKEN")` |
| A playground | `env["API_TOKEN"]` |

Everything uses the new value from the next run on. There is nothing to publish again.

The list says who uses each one. Look at it before you delete one: who reads a name that does not exist gets nothing.

## Try it

Create `GREETING`, and open [Project Env Vars]({{playground:read_env_vars}}) to read it.

## Good to know

- Each project has its own. Use one project for tests and another for real work, with the same names and other values.
- The history of a flow and the output of a playground show `{{env.API_TOKEN}}` in the place of the value, also when another system sends it back. Values with fewer than 8 characters stay, because they can be part of any text.
- When an API fails, the values are taken out of the error message.
- The tests of an API never see the real values.
- The key of an AI provider does not go here. It has [its own place]({{page:ai_providers}}).
