defmodule BlackboexWeb.PublicLive.Chat do
  @moduledoc """
  A chat in its public address. Each message starts the flow, and what the flow gives is the
  reply. The browser keeps the id of the conversation while the tab is open, so a reload goes on
  with it. What went wrong inside is never shown here.
  """
  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.Interfaces.ChatView
  import BlackboexWeb.Components.Interfaces.PublicFrame

  alias Blackboex.Interfaces
  alias BlackboexWeb.PublicLive.Access

  @wait_ms 1_000

  @impl true
  def mount(%{"token" => token}, _session, socket) do
    chat = Interfaces.get_by_token(token, "chat")
    user = Access.user(socket)

    {:ok,
     assign(socket,
       page_title: Access.title(chat, user, "Chat"),
       chat: chat,
       user: user,
       state: Access.state(chat, user),
       conversation_id: nil,
       turns: [],
       error: nil
     )}
  end

  @impl true
  def handle_event("send", %{"message" => text}, %{assigns: %{state: :open}} = socket)
      when is_binary(text),
      do: {:noreply, send_message(socket, text)}

  def handle_event("retry", _params, %{assigns: %{state: :open, turns: [_ | _]}} = socket),
    do: {:noreply, send_message(socket, List.last(socket.assigns.turns).message)}

  def handle_event("new", _params, socket) do
    {:noreply,
     socket
     |> assign(conversation_id: nil, turns: [], error: nil)
     |> push_event("chat:conversation", %{id: nil})}
  end

  # The browser has it from before a reload
  def handle_event("resume", %{"id" => id}, %{assigns: %{state: state, turns: []}} = socket)
      when state in [:open, :closed] and is_binary(id) do
    %{chat: chat, user: user} = socket.assigns

    case Interfaces.turns_of(chat, id, user) do
      [] -> {:noreply, push_event(socket, "chat:conversation", %{id: nil})}
      turns -> {:noreply, socket |> assign(conversation_id: id, turns: turns) |> check_later()}
    end
  end

  def handle_event(event, _params, socket) when event in ~w(send retry resume),
    do: {:noreply, socket}

  @impl true
  def handle_info({:check, id}, %{assigns: %{conversation_id: id}} = socket),
    do: {:noreply, socket |> load() |> check_later()}

  # The person already started another conversation
  def handle_info({:check, _id}, socket), do: {:noreply, socket}

  @impl true
  def render(%{state: state} = assigns) when state in [:missing, :log_in, :forbidden] do
    ~H"""
    <.closed_door state={@state} name="chat" log_in_path={@chat && ~p"/c/#{@chat.token}/log-in"} />
    """
  end

  def render(assigns) do
    ~H"""
    <.public_frame color={@chat.color} class="h-dvh sm:px-4 sm:pt-8">
      <main class="mx-auto flex min-h-0 w-full max-w-2xl flex-1 flex-col">
        <.chat_view
          id="public-chat"
          chat={@chat}
          turns={@turns}
          max_length={Interfaces.max_message_length()}
          closed={@state == :closed}
          error={@error}
          title_tag="h1"
        />
      </main>
      <div class="max-sm:hidden"><.made_with /></div>
    </.public_frame>
    """
  end

  # ── Data ─────────────────────────────────────────────────────

  defp send_message(%{assigns: assigns} = socket, text) do
    case Interfaces.send_message(assigns.chat, assigns.conversation_id, text, assigns.user) do
      {:ok, id} ->
        socket
        |> assign(conversation_id: id, error: nil)
        |> push_event("chat:conversation", %{id: id})
        |> load()
        |> check_later()

      {:error, :closed} ->
        assign(socket, state: :closed)

      {:error, reason} when reason in [:busy, :empty] ->
        socket

      {:error, :too_long} ->
        assign(socket, error: "Use at most #{Interfaces.max_message_length()} characters.")

      {:error, :limit} ->
        assign(socket,
          error: "Too many people are writing now. Your text is still here: try again later."
        )
    end
  end

  defp load(%{assigns: %{chat: chat, conversation_id: id, user: user}} = socket),
    do: assign(socket, turns: Interfaces.turns_of(chat, id, user))

  defp check_later(%{assigns: %{turns: turns, conversation_id: id}} = socket) do
    if Enum.any?(turns, &(&1.result in [:running, :waiting])),
      do: Process.send_after(self(), {:check, id}, @wait_ms)

    socket
  end
end
