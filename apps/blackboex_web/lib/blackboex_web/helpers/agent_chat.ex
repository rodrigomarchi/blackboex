defmodule BlackboexWeb.Helpers.AgentChat do
  @moduledoc "What the chats of the API, flow, page and playground editors have in common."

  require Logger

  import Phoenix.Component, only: [assign: 2]
  import Phoenix.LiveView, only: [put_flash: 3]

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
    assign(socket,
      chat_loading: false,
      chat_slow_timer: nil,
      current_run_id: nil,
      current_stream: nil
    )
  end

  @doc "Starts an empty chat about a page or playground."
  @spec new_chat(Phoenix.LiveView.Socket.t(), map()) :: Phoenix.LiveView.Socket.t()
  def new_chat(%{assigns: %{chat_loading: true}} = socket, _subject),
    do: put_flash(socket, :error, "Wait for the agent response before starting a new chat.")

  def new_chat(socket, subject) do
    case AgentConversations.start_new_conversation(subject) do
      {:ok, _conversation} ->
        socket
        |> assign(chat_messages: [], chat_input: "", current_stream: nil, current_run_id: nil)
        |> put_flash(:info, "New chat started.")

      {:error, reason} ->
        Logger.warning("start_new_conversation failed: #{inspect(reason)}")
        put_flash(socket, :error, "Could not start a new chat.")
    end
  end

  @doc "Cancels the run of the chat of a page or playground."
  @spec cancel_chat(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def cancel_chat(socket) do
    run_id = socket.assigns.current_run_id

    case cancel_run(run_id) do
      {:ok, _run} ->
        cancel_slow_timer(socket)
        unsubscribe_run(run_id)
        message = %{role: "system", content: "Agent run canceled."}

        socket
        |> finish()
        |> assign(chat_messages: socket.assigns.chat_messages ++ [message])
        |> put_flash(:info, "Agent run canceled.")

      {:error, :terminal_run} ->
        cancel_slow_timer(socket)
        unsubscribe_run(run_id)
        socket |> finish() |> put_flash(:info, "Agent run already finished.")

      {:error, reason} ->
        Logger.warning("cancel_run failed: #{inspect(reason)}")
        put_flash(socket, :error, "Could not cancel the agent run.")
    end
  end
end
