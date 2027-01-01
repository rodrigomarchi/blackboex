defmodule BlackboexWeb.Helpers.AgentChat do
  @moduledoc "What the chats of the API, flow, page and playground editors have in common."

  require Logger

  import Phoenix.Component, only: [assign: 2]
  import Phoenix.LiveView, only: [connected?: 1, put_flash: 3]

  alias Blackboex.AgentConversations
  alias Blackboex.Agents.Engine
  alias Blackboex.Agents.Topics
  alias Blackboex.ArtifactProposals
  alias Blackboex.CodeGen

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
      run -> Engine.cancel(run)
    end
  end

  @doc """
  Follows the agent of a subject, and returns the id of the run that is working now, or `nil`.

  Call it before the screen reads anything else: what changes after the read arrives as a
  message, so a screen that opens or reconnects during a run does not lose its end.
  """
  @spec follow(Phoenix.LiveView.Socket.t(), atom(), Ecto.UUID.t()) :: Ecto.UUID.t() | nil
  def follow(socket, subject_type, subject_id) do
    if connected?(socket), do: Topics.subscribe(subject_type, subject_id)

    run = AgentConversations.get_active_run(subject_type, subject_id)
    run && run.id
  end

  @doc """
  Whether a message is about the run that the screen follows. The `run_id` is `nil` when the
  agent could not start: that is about a screen that waits for a run.
  """
  @spec current_run?(Phoenix.LiveView.Socket.t(), Ecto.UUID.t() | nil) :: boolean()
  def current_run?(socket, nil),
    do: socket.assigns.chat_loading and is_nil(socket.assigns.current_run_id)

  def current_run?(socket, run_id), do: socket.assigns.current_run_id == run_id

  @doc "Stops the timer that warns about a slow answer."
  @spec cancel_slow_timer(Phoenix.LiveView.Socket.t()) :: :ok
  def cancel_slow_timer(socket) do
    if timer = socket.assigns[:chat_slow_timer], do: Process.cancel_timer(timer)
    :ok
  end

  @doc "What was said before in the chat of a flow, page or playground."
  @spec messages(atom(), Ecto.UUID.t(), pos_integer()) :: [map()]
  def messages(subject_type, subject_id, limit \\ 200) do
    for event <- list_events(subject_type, subject_id, limit), {role, text} <- said(event) do
      %{role: role, content: text, run_id: event.run_id, timestamp: event.inserted_at}
    end
  end

  @doc """
  The chat when a run starts. A screen that opens before the run exists, as after "Describe it", or
  a second one of the same thing, does not have the request yet.
  """
  @spec started([map()], atom(), Ecto.UUID.t()) :: [map()]
  def started(messages, subject_type, subject_id) do
    case List.last(messages) do
      %{role: "user"} -> messages
      _other -> messages(subject_type, subject_id)
    end
  end

  defp list_events(type, id, limit) do
    AgentConversations.list_active_conversation_events(%{type: type, id: id},
      limit: limit,
      types: [:user_message, :completed, :failed, :canceled, :status_change]
    )
  end

  defp said(%{event_type: :user_message, content: text}), do: [{"user", text}]
  defp said(%{event_type: :completed, content: text}), do: [{"assistant", text || ""}]
  defp said(%{event_type: :failed, content: reason}), do: [{"system", "Agent failed: #{reason}"}]
  defp said(%{event_type: :canceled}), do: [{"system", canceled()}]

  defp said(%{event_type: :status_change, content: "proposal_accepted"}),
    do: [{"note", decision(:accepted)}]

  defp said(%{event_type: :status_change, content: "proposal_rejected"}),
    do: [{"note", decision(:rejected)}]

  defp said(%{event_type: :status_change, content: "plan_discarded"}),
    do: [{"note", decision(:discarded)}]

  defp said(_event), do: []

  @type decision :: :accepted | :rejected | :discarded

  @doc "Adds to the chat what the person decided about a change or a plan."
  @spec decided(Phoenix.LiveView.Socket.t(), decision()) :: Phoenix.LiveView.Socket.t()
  def decided(socket, decision) do
    message = %{role: "note", content: decision(decision)}
    assign(socket, chat_messages: socket.assigns.chat_messages ++ [message])
  end

  @doc "What the chat says when the person decided about a change or a plan."
  @spec decision(decision()) :: String.t()
  def decision(:accepted), do: "The change was accepted."
  def decision(:rejected), do: "The change was rejected."
  def decision(:discarded), do: "The plan was discarded."

  @doc "The lines that change, for `<.text_diff>`. In a text that was empty there is nothing to compare."
  @spec changes(String.t() | nil, String.t() | nil) :: [{:eq | :ins | :del, [String.t()]}] | nil
  def changes(before, proposed) do
    if String.trim(before || "") != "", do: CodeGen.compute_diff(before, proposed || "")
  end

  @doc "What the chat says when the person stopped the agent."
  @spec canceled() :: String.t()
  def canceled, do: "Agent run canceled."

  @doc "The first line of what the agent said, where there is only space for one."
  @spec headline(String.t() | nil) :: String.t() | nil
  def headline(nil), do: nil
  def headline(text), do: text |> String.split("\n", parts: 2) |> hd()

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

  @doc "The chat of a page or playground after an answer that changes nothing."
  @spec answered(Phoenix.LiveView.Socket.t(), String.t(), Ecto.UUID.t() | nil) ::
          Phoenix.LiveView.Socket.t()
  def answered(socket, answer, run_id) do
    cancel_slow_timer(socket)
    message = %{role: "assistant", content: answer, run_id: run_id}

    socket |> finish() |> assign(chat_messages: socket.assigns.chat_messages ++ [message])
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
        message = %{role: "system", content: canceled()}

        socket
        |> finish()
        |> assign(chat_messages: socket.assigns.chat_messages ++ [message])
        |> put_flash(:info, "Agent run canceled.")

      {:error, :terminal_run} ->
        cancel_slow_timer(socket)
        socket |> finish() |> put_flash(:info, "Agent run already finished.")

      {:error, reason} ->
        Logger.warning("cancel_run failed: #{inspect(reason)}")
        put_flash(socket, :error, "Could not cancel the agent run.")
    end
  end
end
