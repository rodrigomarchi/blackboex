defmodule BlackboexWeb.PageLive.Edit do
  @moduledoc """
  Notion-like page editor with WYSIWYG Tiptap editor.
  Navigation between pages is handled by the app sidebar's tree view.
  """
  use BlackboexWeb, :live_view

  on_mount BlackboexWeb.Hooks.PlanReview

  require Logger

  import BlackboexWeb.Components.Editor.ArtifactReviewBar
  import BlackboexWeb.Components.Editor.AgentChat
  import BlackboexWeb.Components.Editor.SaveIndicator
  import BlackboexWeb.Components.Shared.TextDiff
  import BlackboexWeb.Components.Shared.ThingHeader
  import BlackboexWeb.Components.Shared.TiptapEditorField

  alias Blackboex.ArtifactProposals
  alias Blackboex.LLM
  alias Blackboex.PageAgent
  alias Blackboex.Pages
  alias BlackboexWeb.Helpers.AgentChat
  alias BlackboexWeb.Hooks.PlanReview

  @max_chat_messages 200

  @impl true
  def mount(%{"page_slug" => slug}, _session, socket) do
    scope = socket.assigns.current_scope
    project = scope.project
    org = scope.organization

    case Pages.get_page_by_slug(project.id, slug) do
      nil ->
        {:ok,
         socket
         |> put_flash(:error, "Page not found")
         |> push_navigate(to: project_path(socket.assigns.current_scope, "/pages"))}

      %{sample_uuid: uuid} = page when uuid != nil ->
        {:ok, push_navigate(socket, to: project_path(scope, page_path(page)))}

      page ->
        active_run_id = AgentChat.follow(socket, :page, page.id)
        pending_proposal = AgentChat.pending_review(page)
        changes = pending_changes(page, pending_proposal)
        page = page_with_pending_payload(page, pending_proposal)
        chat_messages = AgentChat.messages(:page, page.id, @max_chat_messages)

        {:ok,
         assign(socket,
           page: page,
           form: to_form(Pages.change_page(page)),
           page_title: page.title,
           save_status: :saved,
           chat_open: true,
           chat_messages: chat_messages,
           chat_input: "",
           chat_loading: active_run_id != nil,
           chat_slow_timer: nil,
           current_run_id: active_run_id,
           current_stream: nil,
           current_stream_mode: nil,
           pending_proposal: pending_proposal,
           changes: changes,
           show_changes: true,
           plan_first: false,
           pending_plan: PlanReview.pending(:page, page.id),
           llm_configured?: llm_configured?(project.id),
           configure_url: ~p"/orgs/#{org.slug}/projects/#{project.slug}/settings/integrations"
         )}
    end
  end

  @spec llm_configured?(Ecto.UUID.t()) :: boolean()
  defp llm_configured?(project_id) do
    LLM.configured?(project_id)
  end

  @impl true
  def handle_params(_params, _url, socket) do
    {:noreply, socket}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div
      class="flex h-full w-full overflow-hidden max-md:flex-col"
      id="page-edit-root"
      phx-hook="ResizablePanels"
    >
      <div class="flex-1 flex flex-col min-w-0 overflow-hidden">
        <.thing_header kind={:pages} thing={@page} scope={@current_scope}>
          <:badge><.save_indicator status={@save_status} /></:badge>
          <:actions>
            <.header_action
              icon="hero-sparkles"
              label="Agent"
              color="text-accent-violet"
              on={@chat_open}
              phx-click="toggle_chat"
            />
          </:actions>
        </.thing_header>

        <%!-- Inline title --%>
        <div class="px-8 pt-6 pb-2">
          <.form for={@form} id="page-title-form" phx-change="save_title" phx-submit="save_title">
            <input
              type="text"
              name={@form[:title].name}
              value={@form[:title].value}
              placeholder="Untitled"
              phx-debounce="500"
              maxlength="255"
              class="w-full text-lg font-bold bg-transparent border-none shadow-none p-0 focus:ring-0 focus:outline-none text-foreground placeholder:text-muted-foreground"
            />
          </.form>
        </div>

        <%!-- WYSIWYG editor --%>
        <.artifact_review_bar
          proposal={@pending_proposal}
          label="Page proposal ready"
          show_changes={if @changes, do: @show_changes}
        />
        <div class="flex-1 px-8 py-2 overflow-y-auto">
          <.text_diff :if={@changes && @show_changes} id="page-changes" lines={@changes} wrap />
          <.tiptap_editor_field
            :if={!(@changes && @show_changes)}
            id="page-tiptap-editor"
            value={@page.content || ""}
            event="update_content"
            field="content"
          />
        </div>
      </div>

      <%!-- Resizable Chat Sidebar --%>
      <%= if @chat_open do %>
        <div
          data-resize-handle
          data-resize-direction="horizontal"
          data-resize-target="page-chat-sidebar"
          data-resize-css-var="--page-chat-width"
          class="w-1 cursor-col-resize bg-border hover:bg-primary/50 transition-colors shrink-0 max-md:hidden"
        />
        <aside
          id="page-chat-sidebar"
          class="shrink-0 overflow-hidden max-md:h-1/2 max-md:border-t md:w-[var(--page-chat-width,380px)] md:min-w-[280px] md:max-w-[600px] md:border-l"
        >
          <.agent_chat
            variant={:page}
            messages={@chat_messages}
            input={@chat_input}
            loading={@chat_loading}
            current_stream={@current_stream}
            current_stream_mode={@current_stream_mode}
            cancelable={not is_nil(@current_run_id)}
            plan={@pending_plan}
            plan_first={@plan_first}
            llm_configured?={@llm_configured?}
            configure_url={@configure_url}
          />
        </aside>
      <% end %>
    </div>
    """
  end

  # ── Events ─────────────────────────────────────────────────

  @impl true
  def handle_event("update_content", %{"value" => content}, socket) do
    if socket.assigns.pending_proposal do
      update_pending_page_proposal(socket, content)
    else
      persist_page_content(socket, content)
    end
  end

  @impl true
  def handle_event("toggle_changes", _params, socket),
    do: {:noreply, update(socket, :show_changes, &(not &1))}

  @impl true
  def handle_event("save_title", %{"page" => %{"title" => title}}, socket) do
    case Pages.update_page(socket.assigns.page, %{title: title}) do
      {:ok, page} ->
        {:noreply,
         assign(socket,
           page: page,
           form: to_form(Pages.change_page(page)),
           page_title: page.title,
           save_status: :saved
         )}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset), save_status: :unsaved)}
    end
  end

  # ── Chat (AI Agent) Events ─────────────────────────────────

  @impl true
  def handle_event("toggle_chat", _params, socket) do
    {:noreply, assign(socket, chat_open: !socket.assigns.chat_open)}
  end

  @impl true
  def handle_event("chat_input_change", %{"message" => value}, socket) do
    {:noreply, assign(socket, chat_input: value)}
  end

  @impl true
  def handle_event("send_chat", %{"message" => message}, socket) do
    message = String.trim(message)

    cond do
      message == "" ->
        {:noreply, socket}

      socket.assigns.chat_loading ->
        {:noreply, socket}

      socket.assigns.pending_proposal ->
        {:noreply,
         put_flash(socket, :error, "Review the current proposal before sending another request.")}

      true ->
        dispatch_send_chat(socket, message)
    end
  end

  @impl true
  def handle_event("accept_proposal", _params, socket) do
    case socket.assigns.pending_proposal do
      %{proposal_id: proposal_id} ->
        scope = socket.assigns.current_scope

        case ArtifactProposals.accept_proposal(scope.organization.id, proposal_id, %{
               user_id: scope.user.id
             }) do
          {:ok, %{page: page}} ->
            {:noreply,
             socket
             |> show_page(page)
             |> AgentChat.decided(:accepted)
             |> put_flash(:info, "Proposal applied.")}

          {:error, _reason} ->
            {:noreply, put_flash(socket, :error, "Could not apply proposal.")}
        end

      _ ->
        {:noreply, socket}
    end
  end

  @impl true
  def handle_event("reject_proposal", _params, socket) do
    case socket.assigns.pending_proposal do
      %{proposal_id: proposal_id} ->
        scope = socket.assigns.current_scope

        case ArtifactProposals.reject_proposal(scope.organization.id, proposal_id, %{
               user_id: scope.user.id
             }) do
          {:ok, _proposal} ->
            page = Pages.get_page(scope.project.id, socket.assigns.page.id) || socket.assigns.page

            {:noreply,
             socket
             |> show_page(page)
             |> AgentChat.decided(:rejected)
             |> put_flash(:info, "Proposal rejected.")}

          {:error, _reason} ->
            {:noreply, put_flash(socket, :error, "Could not reject proposal.")}
        end

      _ ->
        {:noreply, socket}
    end
  end

  @impl true
  def handle_event("new_chat", _params, socket) do
    {:noreply, AgentChat.new_chat(socket, page_subject(socket.assigns.page))}
  end

  @impl true
  def handle_event("cancel_chat", _params, socket) do
    {:noreply, socket |> AgentChat.cancel_chat() |> cap_messages_of()}
  end

  # ── AI Agent PubSub ────────────────────────────────────────

  @impl true
  def handle_info({:agent_run_started, %{run_id: run_id}}, socket) do
    {:noreply,
     assign(socket,
       chat_loading: true,
       chat_messages:
         AgentChat.started(socket.assigns.chat_messages, :page, socket.assigns.page.id),
       current_run_id: run_id,
       current_stream: "",
       chat_open: true
     )}
  end

  @impl true
  def handle_info({:agent_stream_reset, %{run_id: run_id}}, socket) do
    if AgentChat.current_run?(socket, run_id),
      do: {:noreply, assign(socket, current_stream: "")},
      else: {:noreply, socket}
  end

  @impl true
  def handle_info({:agent_delta, %{kind: kind, delta: delta, run_id: run_id}}, socket)
      when kind in [:content, :explain] do
    if AgentChat.current_run?(socket, run_id) do
      {:noreply,
       assign(socket,
         current_stream: (socket.assigns.current_stream || "") <> delta,
         current_stream_mode: kind
       )}
    else
      {:noreply, socket}
    end
  end

  @impl true
  def handle_info({:agent_delta, _payload}, socket), do: {:noreply, socket}

  @impl true
  def handle_info(
        {:agent_run_completed, %{run_id: run_id, result: %{kind: :plan}}},
        socket
      ) do
    if AgentChat.current_run?(socket, run_id) do
      AgentChat.cancel_slow_timer(socket)

      {:noreply,
       assign(socket,
         chat_loading: false,
         chat_slow_timer: nil,
         current_run_id: nil,
         current_stream: nil,
         pending_plan: PlanReview.pending(:page, socket.assigns.page.id)
       )}
    else
      {:noreply, socket}
    end
  end

  @impl true
  def handle_info(
        {:agent_run_completed, %{run_id: run_id, result: %{kind: :explain, summary: answer}}},
        socket
      ) do
    if AgentChat.current_run?(socket, run_id),
      do: {:noreply, socket |> AgentChat.answered(answer, run_id) |> cap_messages_of()},
      else: {:noreply, socket}
  end

  @impl true
  def handle_info(
        {:agent_run_completed,
         %{run_id: run_id, result: %{content: content, summary: summary} = result}},
        socket
      ) do
    if AgentChat.current_run?(socket, run_id) do
      AgentChat.cancel_slow_timer(socket)
      project = socket.assigns.current_scope.project
      page = Pages.get_page(project.id, socket.assigns.page.id) || socket.assigns.page
      changes = AgentChat.changes(page.content, content)
      page = %{page | content: content}
      assistant_msg = %{role: "assistant", content: summary, run_id: run_id}
      pending_proposal = AgentChat.completed_review(socket, result)

      {:noreply,
       assign(socket,
         page: page,
         pending_proposal: pending_proposal,
         changes: if(pending_proposal, do: changes),
         show_changes: true,
         chat_loading: false,
         chat_slow_timer: nil,
         current_run_id: nil,
         current_stream: nil,
         chat_messages: cap_messages(socket.assigns.chat_messages ++ [assistant_msg])
       )}
    else
      {:noreply, socket}
    end
  end

  @impl true
  def handle_info({:agent_run_failed, %{reason: reason, run_id: run_id}}, socket) do
    if AgentChat.current_run?(socket, run_id) do
      AgentChat.cancel_slow_timer(socket)
      Logger.warning("PageAgent run #{run_id} failed: #{reason}")
      failure_msg = %{role: "system", content: "Agent failed: #{reason}"}

      {:noreply,
       socket
       |> assign(
         chat_loading: false,
         chat_slow_timer: nil,
         current_run_id: nil,
         current_stream: nil,
         chat_messages: cap_messages(socket.assigns.chat_messages ++ [failure_msg])
       )
       |> put_flash(:error, "Agent failed: #{reason}")}
    else
      {:noreply, socket}
    end
  end

  @impl true
  def handle_info(:chat_slow_warning, socket) do
    if socket.assigns.chat_loading do
      warning = %{
        role: "system",
        content: "The agent is still working. You can wait or cancel it."
      }

      {:noreply,
       assign(socket,
         chat_slow_timer: nil,
         chat_messages: cap_messages(socket.assigns.chat_messages ++ [warning])
       )}
    else
      {:noreply, assign(socket, chat_slow_timer: nil)}
    end
  end

  @impl true
  def handle_info(_msg, socket), do: {:noreply, socket}

  # ── Private ────────────────────────────────────────────────

  defp persist_page_content(socket, content) do
    page = socket.assigns.page
    socket = assign(socket, save_status: :saving)

    case Pages.update_page(page, %{content: content}) do
      {:ok, updated_page} ->
        {:noreply, assign(socket, page: updated_page, save_status: :saved)}

      {:error, _changeset} ->
        {:noreply, assign(socket, save_status: :unsaved)}
    end
  end

  defp update_pending_page_proposal(socket, content) do
    proposal_id = socket.assigns.pending_proposal.proposal_id
    org_id = socket.assigns.current_scope.organization.id
    user_id = socket.assigns.current_scope.user.id

    case ArtifactProposals.update_proposal_payload(
           org_id,
           proposal_id,
           %{"content" => content},
           %{user_id: user_id}
         ) do
      {:ok, proposal} ->
        {:noreply,
         assign(socket,
           page: %{socket.assigns.page | content: content},
           pending_proposal: AgentChat.review(proposal),
           changes: saved_changes(socket, content),
           save_status: :saved
         )}

      {:error, _reason} ->
        {:noreply, assign(socket, save_status: :unsaved)}
    end
  end

  defp saved_changes(socket, proposed) do
    scope = socket.assigns.current_scope
    page = Pages.get_page(scope.project.id, socket.assigns.page.id)
    AgentChat.changes(page && page.content, proposed)
  end

  defp pending_changes(_page, nil), do: nil

  defp pending_changes(page, proposal),
    do: AgentChat.changes(page.content, proposal.payload["content"])

  defp show_page(socket, page) do
    assign(socket,
      page: page,
      form: to_form(Pages.change_page(page)),
      pending_proposal: nil,
      changes: nil
    )
  end

  defp page_subject(page) do
    %{
      type: :page,
      id: page.id,
      organization_id: page.organization_id,
      project_id: page.project_id
    }
  end

  defp page_with_pending_payload(page, nil), do: page

  defp page_with_pending_payload(page, proposal),
    do: %{page | content: proposal.payload["content"]}

  defp dispatch_send_chat(socket, message) do
    opts = if socket.assigns.plan_first, do: [mode: :plan], else: []

    case PageAgent.start(socket.assigns.page, socket.assigns.current_scope, message, opts) do
      {:ok, _job} -> apply_send_chat_success(socket, message)
      {:error, reason} -> apply_send_chat_error(socket, reason)
    end
  end

  defp apply_send_chat_success(socket, message) do
    user_msg = %{role: "user", content: message}
    slow_timer = Process.send_after(self(), :chat_slow_warning, 30_000)

    {:noreply,
     assign(socket,
       chat_input: "",
       chat_loading: true,
       chat_slow_timer: slow_timer,
       chat_messages: cap_messages(socket.assigns.chat_messages ++ [user_msg]),
       chat_open: true
     )}
  end

  defp apply_send_chat_error(socket, :empty_message), do: {:noreply, socket}

  defp apply_send_chat_error(socket, :message_too_long),
    do: {:noreply, put_flash(socket, :error, "Message is too long. Shorten it and try again.")}

  defp apply_send_chat_error(socket, :agent_busy),
    do:
      {:noreply,
       put_flash(socket, :error, "A request is already in progress. Wait a few seconds.")}

  defp apply_send_chat_error(socket, reason) do
    Logger.warning("PageAgent.start failed: #{inspect(reason)}")
    {:noreply, put_flash(socket, :error, "Failed to start the agent. Try again.")}
  end

  # Bound the in-memory chat history so very long sessions don't leak memory
  # and so the rendered DOM stays manageable. Older messages remain in the DB
  # and would re-hydrate on reconnect via AgentChat.messages/3.
  defp cap_messages_of(socket), do: update(socket, :chat_messages, &cap_messages/1)

  defp cap_messages(messages) when length(messages) <= @max_chat_messages, do: messages
  defp cap_messages(messages), do: Enum.take(messages, -@max_chat_messages)
end
