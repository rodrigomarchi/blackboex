# AGENTS.md — ArtifactProposals Context

Facade: `Blackboex.ArtifactProposals` (`artifact_proposals.ex`). Web, workers, and
agent adapters call the facade only.

## Purpose

`ArtifactProposals` is the single durable review/apply layer for generated agent
output across `:api`, `:flow`, `:page`, and `:playground`.

Agent completion creates a pending proposal. The live artifact is not changed until
the user accepts the proposal from the primary editor/canvas shell. Rejecting leaves
the artifact unchanged.

## Modules

| Module | Purpose | File |
|--------|---------|------|
| `ArtifactProposals.Proposals` | State machine, payload edits, accept/reject application | `artifact_proposals/proposals.ex` |
| `ArtifactProposals.ArtifactProposalQueries` | Query builders only | `artifact_proposals/artifact_proposal_queries.ex` |
| `ArtifactProposals.ArtifactProposal` | Polymorphic proposal schema and payload validation | `artifact_proposals/artifact_proposal.ex` |

## Public API

```elixir
create_proposal(subject, attrs)
propose_for_run(subject, run, payload)   # one proposal for each run, also when its job repeats
get_proposal(org_id, proposal_id)
get_proposal_by_run(org_id, run_id)
list_pending_proposals(subject)
update_proposal_payload(org_id, proposal_id, payload, opts \\ %{})
accept_proposal(org_id, proposal_id, opts \\ %{})
reject_proposal(org_id, proposal_id, opts \\ %{})
```

## Payload Contracts

- `:api` — `%{"files" => [%{"path" => path, "content" => content, "file_type" => type}], "api_attrs" => map}`
- `:flow` — `%{"definition" => map}`
- `:page` — `%{"content" => markdown}`
- `:playground` — `%{"code" => code, "code_before" => previous_code}`

## Invariants

1. `run_id` is unique and must belong to the same subject, organization, and project.
2. Only `pending` proposals can be edited, accepted, or rejected.
3. Accept/reject appends a run-scoped `proposal_*` event when the run exists.
4. API acceptance applies files, creates a `chat_edit` version, and only allows safe
   metadata attrs (`description`, `documentation_md`, `example_request`,
   `example_response`, `param_schema`).
5. API acceptance for compiled/published APIs compiles the proposed source overlay
   before writing files, keeps published APIs published, and registers the accepted
   runtime for legacy and project-scoped routes.
6. Flow/page/playground acceptance delegates to the owning context's AI edit API
   (`record_ai_edit`), preserving each context's own invariants.
7. Do not reintroduce API-specific proposal schemas or facade functions in `Apis`.

## Tests

- `Blackboex.ArtifactProposalsTest` covers polymorphic create/update/accept/reject,
  terminal-state handling, safe API attrs, and durable run events.
- Runtime promotion for published APIs is covered in
  `BlackboexWeb.Plugs.DynamicApiRouterTest`.
