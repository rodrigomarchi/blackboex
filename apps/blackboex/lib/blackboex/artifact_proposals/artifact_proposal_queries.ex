defmodule Blackboex.ArtifactProposals.ArtifactProposalQueries do
  @moduledoc """
  Query builders for artifact proposals.

  Pure query construction only: no `Repo.*` calls and no side effects.
  """

  import Ecto.Query, warn: false

  alias Blackboex.ArtifactProposals.ArtifactProposal

  @spec by_id(Ecto.UUID.t()) :: Ecto.Query.t()
  def by_id(proposal_id) do
    ArtifactProposal
    |> where([p], p.id == ^proposal_id)
  end

  @spec by_id_for_update(Ecto.UUID.t()) :: Ecto.Query.t()
  def by_id_for_update(proposal_id) do
    proposal_id
    |> by_id()
    |> lock("FOR UPDATE")
  end

  @spec by_org_and_id(Ecto.UUID.t(), Ecto.UUID.t()) :: Ecto.Query.t()
  def by_org_and_id(organization_id, proposal_id) do
    ArtifactProposal
    |> where([p], p.organization_id == ^organization_id and p.id == ^proposal_id)
  end

  @spec by_org_and_run(Ecto.UUID.t(), Ecto.UUID.t()) :: Ecto.Query.t()
  def by_org_and_run(organization_id, run_id) do
    ArtifactProposal
    |> where([p], p.organization_id == ^organization_id and p.run_id == ^run_id)
  end

  @spec pending_for_subject(atom(), Ecto.UUID.t()) :: Ecto.Query.t()
  def pending_for_subject(subject_type, subject_id) do
    ArtifactProposal
    |> where(
      [p],
      p.subject_type == ^subject_type and p.subject_id == ^subject_id and p.status == "pending"
    )
    |> order_by([p], desc: p.inserted_at)
  end
end
