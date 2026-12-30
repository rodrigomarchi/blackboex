An organization has projects, and a project has everything that you build. People belong to the organization, and can have a role in each project.

## Projects

Use one project for each subject or client: each one has its own flows, tables, keys, env vars and AI provider. Create it in [Projects]({{org:/projects}}).

## Invite someone

In [Members]({{org:/members}}), choose **Invite member**, write the email and choose the role. The person gets an email. When the server has no email, you get a link to send.

## Roles in the organization

| Role | Can |
|---|---|
| `owner` | Everything, and also invite, remove and change the role of people |
| `admin` | See and change all the projects, publish APIs and manage their keys |
| `member` | Work in the projects where somebody added them |

## Roles in a project

Add people in the [members of the project]({{screen:/members}}).

| Role | Can |
|---|---|
| `admin` | Change the settings and the people, publish and delete |
| `editor` | Create and change |
| `viewer` | See |

The two roles add up: a `member` of the organization can already create and change in the projects that they are in.

> [!NOTE]
> People who only use a form or a chat need no account, unless you choose **Only the project**.

## Settings

The [settings of the project]({{screen:/settings/general}}) have its name, its people, API keys, env vars and AI providers, and the numbers of its APIs, flows and AI calls.
