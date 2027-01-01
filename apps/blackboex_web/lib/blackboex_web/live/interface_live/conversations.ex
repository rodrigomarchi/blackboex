defmodule BlackboexWeb.InterfaceLive.Conversations do
  @moduledoc "What people talked about in a chat, and what the flow did with each message."
  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.Interfaces.ChatView
  import BlackboexWeb.Components.Interfaces.InterfaceStatus, only: [interface_status: 1]
  import BlackboexWeb.Components.Interfaces.Uses
  import BlackboexWeb.Components.Shared.ColorSwatches, only: [scope_class: 1]
  import BlackboexWeb.Components.Shared.LinkTabs
  import BlackboexWeb.Components.Shared.Pager
  import BlackboexWeb.Components.Shared.ThingHeader
  import BlackboexWeb.Components.TimeFormat
  import BlackboexWeb.InterfaceLive.Helpers

  alias Blackboex.Interfaces

  @page_size 30
  @days 30
  @refresh_ms 5_000

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    socket = socket |> assign_kind() |> assign(chat: nil)

    {:ok,
     with_interface(socket, id, fn chat ->
       if connected?(socket), do: :timer.send_interval(@refresh_ms, :refresh)

       assign(socket,
         page_title: "Conversations of #{chat.title}",
         path: "#{socket.assigns.base}/#{chat.id}/conversations",
         flow_path: project_path(socket.assigns.current_scope, "/flows/#{chat.flow.id}/edit"),
         chat: chat
       )
     end)}
  end

  @impl true
  def handle_params(_params, _uri, %{assigns: %{chat: nil}} = socket), do: {:noreply, socket}

  def handle_params(params, _uri, socket) do
    {:noreply,
     socket
     |> assign(page: read_page(params["page"]), chosen_id: params["conversation"])
     |> load()}
  end

  @impl true
  def handle_info(:refresh, socket), do: {:noreply, load(socket)}

  @impl true
  def render(%{chat: nil} = assigns), do: ~H""

  def render(assigns) do
    ~H"""
    <.thing_header kind={:chats} thing={@chat} scope={@current_scope}>
      <:badge><.interface_status interface={@chat} /></:badge>
      <:actions>
        <.link_tabs tabs={tabs(@base, @chat, @total)} active={:uses} size="sm" />
      </:actions>
    </.thing_header>

    <div class={["flex min-h-0 flex-1 flex-col", scope_class(@chat.color)]}>
      <.no_uses
        :if={@total == 0}
        interface={@chat}
        title="No conversations yet"
        icon={@about.uses_icon}
        url={public_url(@chat)}
        path={"#{@base}/#{@chat.id}"}
      />
      <.use_stats :if={@total > 0} count={@count} unit="Messages" />

      <div :if={@total > 0} class="flex min-h-0 flex-1 max-md:flex-col">
        <nav
          class="flex shrink-0 flex-col max-md:max-h-52 max-md:border-b md:w-80 md:border-r"
          aria-label="Conversations"
        >
          <ul class="min-h-0 flex-1 divide-y overflow-y-auto">
            <li :for={conversation <- @conversations}>
              <.link
                patch={with_params(@path, page: @page, conversation: conversation.id)}
                aria-current={conversation.id == @chosen_id && "true"}
                class={[
                  "block border-l-2 px-4 py-3 transition-colors hover:bg-muted/40",
                  if(conversation.id == @chosen_id,
                    do: "border-l-primary bg-primary/10",
                    else: "border-l-transparent"
                  )
                ]}
                data-role="conversation"
                data-id={conversation.id}
              >
                <span class="line-clamp-2 text-sm font-medium">{conversation.message}</span>
                <span class="mt-1.5 flex items-center gap-2 text-xs text-muted-foreground">
                  <.flow_status status={conversation.status} label={false} />
                  <span class="min-w-0 flex-1 truncate">{conversation.from || "Visitor"}</span>
                  <span class="inline-flex items-center gap-1 tabular-nums" title="Messages">
                    <.icon name="hero-chat-bubble-left-micro" class="size-3" /> {conversation.turns}
                  </span>
                  <span class="shrink-0">{since(conversation.last_at, @now)}</span>
                </span>
              </.link>
            </li>
          </ul>
          <.pager page={@page} pages={@pages} path={&with_params(@path, page: &1)} />
        </nav>

        <section
          class="min-w-0 flex-1 overflow-y-auto px-6 py-8"
          aria-label="Messages"
          data-role="open-conversation"
        >
          <div class="mx-auto max-w-2xl">
            <.chat_turns turns={@turns} greeting={@chat.greeting}>
              <:after_turn :let={turn}>
                <.link
                  navigate={"#{@flow_path}?execution=#{turn.id}"}
                  class="inline-flex items-center gap-1.5 text-xs text-muted-foreground hover:text-foreground hover:underline"
                >
                  <.icon name="hero-arrow-path-micro" class="size-3 text-accent-violet" />
                  See each step <span aria-hidden="true">·</span> {since(turn.at, @now)}
                </.link>
              </:after_turn>
            </.chat_turns>
          </div>
        </section>
      </div>
    </div>
    """
  end

  # ── Data ─────────────────────────────────────────────────────

  defp load(%{assigns: %{chat: chat, page: page, chosen_id: chosen_id}} = socket) do
    total = Interfaces.count_conversations(chat)
    offset = (page - 1) * @page_size
    conversations = Interfaces.list_conversations(chat, limit: @page_size, offset: offset)
    # Stays the same after a refresh, so what the person reads does not change
    open_id = chosen_id || List.first(conversations)[:id]

    assign(socket,
      now: DateTime.utc_now(),
      count: Interfaces.use_counts([chat], @days)[chat.id],
      total: total,
      pages: max(ceil(total / @page_size), 1),
      conversations: conversations,
      chosen_id: open_id,
      turns: Interfaces.turns(chat, open_id)
    )
  end
end
