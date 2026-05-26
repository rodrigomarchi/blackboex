defmodule Blackboex.Apis.ApiEditProposalQueries do
  @moduledoc """
  Query builders for API edit proposals.
  """

  import Ecto.Query, warn: false

  alias Blackboex.Apis.ApiEditProposal

  @spec by_id(Ecto.UUID.t()) :: Ecto.Query.t()
  def by_id(proposal_id) do
    ApiEditProposal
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
    ApiEditProposal
    |> where([p], p.organization_id == ^organization_id and p.id == ^proposal_id)
  end

  @spec by_org_and_run(Ecto.UUID.t(), Ecto.UUID.t()) :: Ecto.Query.t()
  def by_org_and_run(organization_id, run_id) do
    ApiEditProposal
    |> where([p], p.organization_id == ^organization_id and p.run_id == ^run_id)
  end

  @spec pending_for_api(Ecto.UUID.t()) :: Ecto.Query.t()
  def pending_for_api(api_id) do
    ApiEditProposal
    |> where([p], p.api_id == ^api_id and p.status == "pending")
    |> order_by([p], desc: p.inserted_at)
  end
end
