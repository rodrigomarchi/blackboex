An organization has projects, and a project has everything that you build. People belong to the organization, and can have a role in each project.

## Projects

Use one project for each subject or client: each one has its own flows, tables, keys, env vars and AI provider. Create it in [Projects]({{org:/projects}}), with **New project**. That list shows what each one has inside, how many decisions wait and how many runs failed today.

To take a flow, an API or a playground to another project, choose **Move to a project** in the menu of its card.

## Invite someone

In [Members]({{org:/members}}), choose **Invite member**, write the email and choose the role. The person gets an email. When the server has no email, you get a link to send.

To protect the accounts, an owner can ask everyone for the [login in two steps]({{page:two_steps}}).

## Roles in the organization

| Role | Can |
|---|---|
| `owner` | Everything, and also invite, remove and change the role of people |
| `admin` | See and change all the projects, publish APIs and manage their keys |
| `member` | Work in the projects where somebody added them |

Owners and admins also see [who did what]({{page:activity}}).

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

The [settings of the project]({{screen:/settings/general}}) have its name, its people, API keys, env vars and AI providers, the numbers of its APIs and flows, and [what its AI spends]({{page:ai_spending}}).

### For how long the history stays

A project keeps the runs of its flows, the calls of its APIs and the runs of the AI agents for **90 days** after they end. In **History**, in the same settings, choose from 30 days to a year, or to keep everything. The screen says how much a shorter time deletes, before you save.

What still runs, or waits for a person, is never deleted. The rows of the [tables]({{page:tables}}) stay for as long as you want.

This project of examples keeps everything.
