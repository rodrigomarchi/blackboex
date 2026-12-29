defmodule Blackboex.ArtifactProposals do
  @moduledoc """
  Public facade for reviewable artifact proposals produced by agents.

  A proposal is the post-generation review gate for one concrete artifact
  (`:api`, `:flow`, `:page`, or `:playground`). Agent runs write proposals; only
  `accept_proposal/3` mutates the live artifact.
  """

  alias Blackboex.ArtifactProposals.ArtifactProposal

  @type subject ::
          Blackboex.Apis.Api.t()
          | Blackboex.Flows.Flow.t()
          | Blackboex.Pages.Page.t()
          | Blackboex.Playgrounds.Playground.t()

  @type accept_result :: map()

  @spec create_proposal(subject(), map()) ::
          {:ok, ArtifactProposal.t()}
          | {:error, Ecto.Changeset.t() | :run_not_found | :run_scope_mismatch}
  defdelegate create_proposal(subject, attrs), to: Blackboex.ArtifactProposals.Proposals

  @spec propose_for_run(subject(), struct(), map()) ::
          {:ok, %{proposal_id: Ecto.UUID.t()}}
          | {:error, Ecto.Changeset.t() | :run_not_found | :run_scope_mismatch}
  defdelegate propose_for_run(subject, run, payload), to: Blackboex.ArtifactProposals.Proposals

  @spec get_proposal(Ecto.UUID.t(), Ecto.UUID.t()) :: ArtifactProposal.t() | nil
  defdelegate get_proposal(organization_id, proposal_id),
    to: Blackboex.ArtifactProposals.Proposals

  @spec get_proposal_by_run(Ecto.UUID.t(), Ecto.UUID.t()) :: ArtifactProposal.t() | nil
  defdelegate get_proposal_by_run(organization_id, run_id),
    to: Blackboex.ArtifactProposals.Proposals

  @spec list_pending_proposals(subject()) :: [ArtifactProposal.t()]
  defdelegate list_pending_proposals(subject), to: Blackboex.ArtifactProposals.Proposals

  @spec update_proposal_payload(Ecto.UUID.t(), Ecto.UUID.t(), map(), map()) ::
          {:ok, ArtifactProposal.t()}
          | {:error, :not_found | :forbidden | {:terminal_state, String.t()} | Ecto.Changeset.t()}
  defdelegate update_proposal_payload(organization_id, proposal_id, payload, opts \\ %{}),
    to: Blackboex.ArtifactProposals.Proposals

  @spec accept_proposal(Ecto.UUID.t(), Ecto.UUID.t(), map()) ::
          {:ok, accept_result()}
          | {:error,
             :not_found
             | :forbidden
             | :compilation_failed
             | :runtime_registration_failed
             | {:terminal_state, String.t()}
             | Ecto.Changeset.t()
             | term()}
  defdelegate accept_proposal(organization_id, proposal_id, opts \\ %{}),
    to: Blackboex.ArtifactProposals.Proposals

  @spec reject_proposal(Ecto.UUID.t(), Ecto.UUID.t(), map()) ::
          {:ok, ArtifactProposal.t()}
          | {:error, :not_found | :forbidden | {:terminal_state, String.t()} | term()}
  defdelegate reject_proposal(organization_id, proposal_id, opts \\ %{}),
    to: Blackboex.ArtifactProposals.Proposals
end
