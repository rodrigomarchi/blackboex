defmodule BlackboexWeb.PublicLive.Chat do
  @moduledoc """
  A chat in its public address. Each message starts the flow, and what the flow gives is the
  reply. The browser keeps the id of the conversation while the tab is open, so a reload goes on
  with it. What went wrong inside is never shown here.
  """
  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.Interfaces.ChatView
  import BlackboexWeb.Components.Interfaces.PublicFrame

  alias Blackboex.Files
  alias Blackboex.Files.Upload
  alias Blackboex.Interfaces
  alias BlackboexWeb.FileAccess
  alias BlackboexWeb.FileUploads
  alias BlackboexWeb.PublicLive.Access

  @wait_ms 1_000

  @impl true
  def mount(%{"token" => token}, _session, socket) do
    chat = Interfaces.get_by_token(token, "chat")
    user = Access.user(socket)

    {:ok,
     socket
     |> allow_files(chat)
     |> assign(
       page_title: Access.title(chat, user, "Chat"),
       chat: chat,
       user: user,
       state: Access.state(chat, user, socket.assigns.live_action),
       writing: nil,
       conversation_id: nil,
       turns: [],
       error: nil
     )}
  end

  @impl true
  def handle_event("send", %{"message" => text}, %{assigns: %{state: :open}} = socket)
      when is_binary(text) do
    case FileUploads.read(socket, :files) do
      {:ok, uploads} -> {:noreply, send_message(socket, text, uploads)}
      {:error, _problem} -> {:noreply, assign(socket, error: "Check the files first.")}
    end
  end

  def handle_event("suggest", %{"message" => text}, %{assigns: %{state: :open}} = socket)
      when is_binary(text),
      do: {:noreply, send_message(socket, text, [])}

  # The files of the last message are in the project already, and the new one gets its own
  def handle_event("retry", _params, %{assigns: %{state: :open, turns: [_ | _]}} = socket) do
    %{message: text, files: files} = List.last(socket.assigns.turns)
    project_id = socket.assigns.chat.flow.project_id

    uploads =
      for %{"file_id" => id} <- files,
          file = Files.get(project_id, id),
          {:ok, content} <- [Files.read(file)],
          do: %Upload{name: file.name, content: content}

    {:noreply, send_message(socket, text, uploads)}
  end

  def handle_event("write", _params, socket), do: {:noreply, assign(socket, error: nil)}

  def handle_event("cancel_file", params, socket),
    do: {:noreply, FileUploads.cancel(socket, params)}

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
      turns -> {:noreply, socket |> assign(conversation_id: id, turns: turns) |> wait()}
    end
  end

  def handle_event(event, _params, socket) when event in ~w(send suggest retry resume),
    do: {:noreply, socket}

  @impl true
  def handle_info({:check, id}, %{assigns: %{conversation_id: id}} = socket),
    do: {:noreply, socket |> load() |> check_later()}

  # The person already started another conversation
  def handle_info({:check, _id}, socket), do: {:noreply, socket}

  def handle_info({:answered, _id}, socket), do: {:noreply, load(socket)}

  # Each one has all the text until now
  def handle_info({:writing, id, text}, socket),
    do: {:noreply, assign(socket, writing: %{id: id, text: Interfaces.unfinished_answer(text)})}

  @impl true
  def render(%{state: state} = assigns) when state in [:missing, :log_in, :forbidden] do
    ~H"""
    <.closed_door state={@state} name="chat" log_in_path={@chat && ~p"/c/#{@chat.token}/log-in"} />
    """
  end

  def render(assigns) do
    ~H"""
    <.public_frame
      color={@chat.color}
      look={@chat.look}
      class={["h-dvh", @live_action == :show && "sm:px-4 sm:pt-8"]}
    >
      <main class="mx-auto flex min-h-0 w-full max-w-2xl flex-1 flex-col">
        <.chat_view
          id="public-chat"
          chat={@chat}
          turns={@turns}
          writing={@writing}
          max_length={Interfaces.max_message_length()}
          closed={@state == :closed}
          error={@error}
          upload={@chat.accept_files && @uploads.files}
          file_path={&FileAccess.signed_path(&1, @chat.flow.project_id)}
          title_tag="h1"
        />
      </main>
      <div :if={@live_action == :show} class="max-sm:hidden"><.made_with /></div>
    </.public_frame>
    """
  end

  # ── Data ─────────────────────────────────────────────────────

  defp allow_files(socket, nil), do: socket

  defp allow_files(socket, chat) do
    FileUploads.allow(socket, :files, chat.flow.project_id, max: Interfaces.max_message_files())
  end

  defp send_message(%{assigns: assigns} = socket, text, uploads) do
    message = %{text: text, uploads: uploads}

    case Interfaces.send_message(assigns.chat, assigns.conversation_id, message, assigns.user) do
      {:ok, id} ->
        socket
        |> FileUploads.clear(:files)
        |> assign(conversation_id: id, error: nil)
        |> push_event("chat:conversation", %{id: id})
        |> load()
        |> wait()

      {:error, :closed} ->
        assign(socket,
          error:
            "This chat just closed, and your message was not sent. What you wrote is still here: copy it."
        )

      {:error, reason} when reason in [:busy, :empty] ->
        socket

      {:error, :too_long} ->
        assign(socket, error: "Use at most #{Interfaces.max_message_length()} characters.")

      {:error, :too_many_files} ->
        assign(socket, error: "Send at most #{Interfaces.max_message_files()} files at a time.")

      {:error, {:file, problem}} ->
        assign(socket, error: "The file #{problem}.")

      {:error, :limit} ->
        assign(socket,
          error: "Too many people are writing now. Your text is still here: try again later."
        )
    end
  end

  defp load(%{assigns: %{chat: chat, conversation_id: id, user: user}} = socket),
    do: assign(socket, turns: Interfaces.turns_of(chat, id, user))

  # Shows the answer while the AI writes it. The one that counts is in the database
  defp wait(socket) do
    for %{id: id, result: :running} <- socket.assigns.turns, do: Interfaces.follow_answer(id)
    check_later(socket)
  end

  defp check_later(%{assigns: %{turns: turns, conversation_id: id}} = socket) do
    if Enum.any?(turns, &(&1.result in [:running, :waiting])),
      do: Process.send_after(self(), {:check, id}, @wait_ms)

    socket
  end
end
