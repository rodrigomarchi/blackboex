defmodule BlackboexWeb.Helpers.AgentChat do
  @moduledoc "What the chats of the API, flow, page and playground editors have in common."

  alias Blackboex.AgentConversations
  alias Blackboex.Agents.Topics
  alias Blackboex.ArtifactProposals

  @type review :: %{
          proposal_id: Ecto.UUID.t(),
          summary: String.t() | nil,
          payload: map(),
          status: String.t()
        }

  @doc "The change that waits for the decision of the person, or `nil`."
  @spec pending_review(struct()) :: review() | nil
  def pending_review(subject) do
    case ArtifactProposals.list_pending_proposals(subject) do
      [proposal | _older] -> review(proposal)
      [] -> nil
    end
  end

  @doc "The change that a finished run proposes, when nobody decided about it yet."
  @spec completed_review(Phoenix.LiveView.Socket.t(), map()) :: review() | nil
  def completed_review(socket, result) do
    proposal_id = result[:proposal_id] || result["proposal_id"]
    org_id = socket.assigns.current_scope.organization.id

    case proposal_id && ArtifactProposals.get_proposal(org_id, proposal_id) do
      %{status: "pending"} = proposal -> review(proposal)
      _none -> nil
    end
  end

  @spec review(struct()) :: review()
  def review(proposal) do
    %{
      proposal_id: proposal.id,
      summary: proposal.summary,
      payload: proposal.payload || %{},
      status: proposal.status
    }
  end

  @spec cancel_run(Ecto.UUID.t() | nil) :: {:ok, struct()} | {:error, term()}
  def cancel_run(run_id) do
    case run_id && AgentConversations.get_run(run_id) do
      nil -> {:error, :missing_run}
      run -> AgentConversations.cancel_run(run)
    end
  end

  @spec unsubscribe_run(Ecto.UUID.t()) :: :ok
  def unsubscribe_run(run_id),
    do: Phoenix.PubSub.unsubscribe(Blackboex.PubSub, Topics.run_topic(run_id))

  @doc "Stops the timer that warns about a slow answer."
  @spec cancel_slow_timer(Phoenix.LiveView.Socket.t()) :: :ok
  def cancel_slow_timer(socket) do
    if timer = socket.assigns[:chat_slow_timer], do: Process.cancel_timer(timer)
    :ok
  end

  @doc "The chat of a page or playground after the run ended."
  @spec finish(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def finish(socket) do
    Phoenix.Component.assign(socket,
      chat_loading: false,
      chat_slow_timer: nil,
      current_run_id: nil,
      current_stream: nil
    )
  end
end
