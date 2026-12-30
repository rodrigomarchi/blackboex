# Samples Context

`Blackboex.Samples.Manifest` is the single source of truth for platform samples/templates.

`Blackboex.Samples` is the facade for the "Examples" project of each organization. It sits above
the contexts of the samples, which never call it:

| Function | Use |
|----------|-----|
| `provision_for_org/3` | Creates the project, the membership of the user and, by default, the samples |
| `sync_workspace/2` | Updates the samples of one project, by `sample_uuid` |
| `sync_all_workspaces/1` | The same for all of them, or only for `:org_id` or `:project_id` |
| `dry_run/1` | Counts what a sync would update |
| `sync_outdated/0` | Updates the projects of an older version. `Workers.SamplesSyncWorker` calls it when the app starts |
| `guide/1` | The pages of the guide in a project, in the order to read them: `%{page, sample}` |
| `guide_page/2` | The page that explains a screen (`"/tables"`), in the Examples project of an organization |

## A New Feature Needs Two Things Here

1. **A page of the guide**, or a part of one, that says what it does and how to use it.
2. **An example that works** in the Examples project, which the page links to. The screen of the
   feature must have something to see: add it to `Samples.Activity` when a sample alone is empty.

`Blackboex.Samples.GuideTest` and `BlackboexWeb.GuideTest` fail when a screen, a step, a column
type or a role has no explanation, when a link points to nothing, and when a page names a button
that does not exist.

## Current Inventory

| Kind | Count | Module |
|------|-------|--------|
| `:api` | 19 | `Samples.Api` delegates to modules in `ApiTemplates.*` |
| `:flow` | 32 | `Samples.Flow` uses 31 `FlowTemplates.*` modules plus `echo_transform/0` |
| `:form`, `:chat` | 6 and 5 | `Samples.Interface`, from `Interfaces.starters/1`. Each one brings its flow, and its table or its documents |
| `:page` | 28 | `Samples.Page`: the guide |
| `:playground` | 20 | `Samples.Playground` |

`Samples.Activity` adds what happened: rows in the tables, files (`priv/samples/files`), a PDF in a collection of documents, a request that waits in Approvals, a
run that failed and called its error flow, tests of quality (Lead Scoring has one that is not good on
purpose), and a paused schedule. It runs once for each example.

The version is `Blackboex.Samples.Manifest.@version`. Change it whenever a sample changes: that is
what makes the installed projects update.

## Sync

- The order is flows, forms and chats, APIs, playgrounds, activity, and the guide last, because its
  links need the addresses of the others.
- An example that a person changed since the last sync (`sample_synced_at`) is left as it is.
- The pages of the guide always follow the product. To change one, a person makes a copy.
- An example that a person deleted comes back with the next version.
- Records without `sample_uuid` belong to people and are never touched.

## Guide

`Samples.Page` has the title, icon, category and screens of each page. The text is in
`priv/samples/guide/<id>.md`:

```
welcome
├── first_automation
├── flows ── flow_steps, flow_data, flow_ai, flow_webhooks, flow_repair, flow_quality, flow_copies
├── schedules, forms, chats, approvals, tables, knowledge, files
├── apis ── api_test_publish
├── playgrounds, pages_doc
├── ai_agents, ai_providers, env_vars, people, self_hosting
└── examples
```

Rules of the texts:

- Write for the person who uses the product: what it is, "Try it" with an example, how to create one.
- No title of the first level: the screen shows it.
- **Bold is only for names on the screen.** A test looks for each one in the source.
- `screens` in `Samples.Page` says which screens the page explains. The Guide link opens it from there.

| Placeholder | Becomes |
|-------------|---------|
| `{{flow:hello_world}}`, also `api`, `form`, `chat`, `playground`, `page` | The address of the example |
| `{{screen:/tables}}` | A screen of the project |
| `{{org:/members}}` | A screen of the organization |
| `{{examples:flow}}` | The list of every example of a kind |

## Playground Categories

| Category | Examples |
|----------|----------|
| Elixir | enum_basics, pipe_operator, pattern_matching, with_clauses, comprehensions, map_keyword, streams_lazy, string_manipulation, date_time_math, regex_validation, range_basics, tuple_basics, error_handling, atom_safety |
| Blackboex | call_echo_flow, read_env_vars, http_get, http_post_json |
| Data | jason_parsing, base64_encoding |

Every Playground example must respect the `Blackboex.Playgrounds.Executor` sandbox: only allowlisted modules, no `File`, `System`, `:erlang`, `:os`, `defmodule`, or `Function.capture`.

## Rules

- Add examples of every kind through `Blackboex.Samples.*`.
- API template payload modules live under `Blackboex.Samples.ApiTemplates.*`.
- Flow template payload modules live under `Blackboex.Samples.FlowTemplates.*`.
- Build flow templates with `FlowTemplates.Builder` (`definition/2`, `node/4`, `edges/1`, `linear_edges/1`, `field`, `variable/3`, `mapping`).
- A flow that needs a table or other flows says so in `needs` (`flows/AGENTS.md`), and gets them in the project.
- Do not add parallel sample lists in seeds, UI components, or context modules.
- `sample_uuid` is stable identity. Do not change it for the same logical sample.
- `Apis.Templates` and `Flows.Templates` are compatibility adapters over the manifest.
- Page samples may set `parent_sample_uuid` to nest under another sample page, validated by `Blackboex.Samples.ManifestTest`.
- Playground samples may set `flow_sample_uuid` so `{{flow:UUID:org_id}}`, `{{flow:UUID:project_id}}`, and `{{flow:UUID:flow_slug}}` placeholders are resolved during provisioning.
- Interpolation inside heredocs must be escaped as `\#{...}` when the literal text should survive compilation.
