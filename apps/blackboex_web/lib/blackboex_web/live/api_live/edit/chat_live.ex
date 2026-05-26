defmodule BlackboexWeb.ApiLive.Edit.ChatLive do
  @moduledoc false

  use BlackboexWeb, :live_view

  import BlackboexWeb.ApiLive.Edit.EditorShell
  import BlackboexWeb.Components.Editor.FileTree
  import BlackboexWeb.Components.Editor.FileEditor
  import BlackboexWeb.Components.Shared.LlmNotConfiguredBanner

  require Logger

  alias Blackboex.Apis
  alias Blackboex.CodeGen.DiffEngine
  alias Blackboex.Conversations, as: AgentConversations
  alias Blackboex.ProjectEnvVars
  alias Blackboex.Projects
  alias BlackboexWeb.ApiLive.Edit.ChatLiveHelpers, as: H
  alias BlackboexWeb.ApiLive.Edit.Shared

  @command_palette_events ~w(toggle_command_palette close_panels command_palette_search
    command_palette_navigate command_palette_exec command_palette_exec_first)

  @impl true
  def mount(params, _session, socket) do
    case Shared.load_api(socket, params) do
      {:ok, socket} ->
        api_id = socket.assigns.api.id
        {agent_conversation, active_run_id} = resolve_agent_state(api_id)

        Phoenix.PubSub.subscribe(Blackboex.PubSub, "api:#{api_id}")

        {agent_events, current_run} = load_conversation_events(agent_conversation)

        api = socket.assigns.api
        files = Apis.list_files_with_virtual(api)
        source_content = files_content(files, "source")
        test_content = files_content(files, "test")
        pending_edit = load_pending_edit(api, files)

        {llm_configured?, configure_url} = resolve_llm_context(socket.assigns.org, api)

        socket =
          assign(socket,
            chat_input: "",
            chat_loading: active_run_id != nil,
            pending_edit: pending_edit,
            streaming_tokens: "",
            pipeline_status: nil,
            pre_edit_code: nil,
            current_run_id: active_run_id,
            current_run: current_run,
            agent_events: agent_events,
            agent_conversation: agent_conversation,
            code: source_content,
            test_code: test_content,
            files: files,
            selected_file: Enum.find(files, &(&1.path == "/src/handler.ex")),
            editor_live_content: nil,
            confirm: nil,
            llm_configured?: llm_configured?,
            configure_url: configure_url
          )

        {:ok, socket}

      {:error, socket} ->
        {:ok, socket}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.editor_shell {shared_shell_assigns(assigns)} active_tab="chat">
      <div class="flex h-full min-h-0">
        <%!-- File Tree (left) --%>
        <div class="w-48 shrink-0">
          <.file_tree
            files={@files}
            selected_path={if(@selected_file, do: @selected_file.path)}
            generating={@chat_loading}
          />
        </div>
        <%!-- Code Editor (center) --%>
        <div class="flex-1 min-w-0">
          <.file_editor
            file={@selected_file}
            live_content={@editor_live_content}
            streaming={@chat_loading}
            read_only={@selected_file && Map.get(@selected_file, :read_only, false)}
          />
        </div>
        <%!-- Chat Panel (right) --%>
        <div class="w-[420px] shrink-0 border-l flex flex-col min-h-0">
          <div :if={!@llm_configured?} class="px-3 pt-3">
            <.llm_not_configured_banner project_url={@configure_url} />
          </div>
          <.live_component
            module={BlackboexWeb.Components.Editor.ChatPanel}
            id="chat-panel"
            events={@agent_events}
            input={@chat_input}
            loading={@chat_loading or @generation_status in ["pending", "generating", "validating"]}
            api_id={@api.id}
            pending_edit={@pending_edit}
            template_type={@api.template_type}
            streaming_tokens={if(@chat_loading, do: @streaming_tokens, else: "")}
            run={@current_run}
            pipeline_status={@pipeline_status}
            cancelable={not is_nil(@current_run_id)}
          />
        </div>
      </div>

      <.confirm_dialog
        :if={@confirm}
        title={@confirm.title}
        description={@confirm.description}
        variant={@confirm[:variant] || :warning}
        confirm_label={@confirm[:confirm_label] || "Confirm"}
      />
    </.editor_shell>
    """
  end

  @impl true
  def handle_params(_params, _uri, socket), do: {:noreply, socket}

  # ── Command Palette Delegation ────────────────────────────────────────

  @impl true
  def handle_event(event, params, socket) when event in @command_palette_events do
    Shared.handle_command_palette(event, params, socket)
  end

  # ── Confirm Dialog ────────────────────────────────────────────────────

  @impl true
  def handle_event("request_confirm", params, socket) do
    confirm = H.build_confirm(params["action"], params)
    {:noreply, assign(socket, confirm: confirm)}
  end

  @impl true
  def handle_event("dismiss_confirm", _params, socket) do
    {:noreply, assign(socket, confirm: nil)}
  end

  @impl true
  def handle_event("execute_confirm", _params, socket) do
    case socket.assigns.confirm do
      nil ->
        {:noreply, socket}

      %{event: event, meta: meta} ->
        handle_event(event, meta, assign(socket, confirm: nil))
    end
  end

  # ── File Tree Events ──────────────────────────────────────────────────

  def handle_event("select_file", %{"path" => path}, socket) do
    file = Enum.find(socket.assigns.files, &(&1.path == path))

    {:noreply,
     socket
     |> assign(selected_file: file)
     |> recompute_editor_content()}
  end

  def handle_event("copy_file", _params, socket) do
    content = socket.assigns.editor_live_content || get_selected_content(socket)
    {:noreply, push_event(socket, "copy_to_clipboard", %{text: content})}
  end

  def handle_event("download_file", _params, socket) do
    content = socket.assigns.editor_live_content || get_selected_content(socket)
    filename = H.filename_from_path(socket.assigns.selected_file)
    {:noreply, push_event(socket, "download_file", %{content: content, filename: filename})}
  end

  # ── Tab-Specific Events ───────────────────────────────────────────────

  def handle_event("send_chat", %{"chat_input" => ""}, socket) do
    {:noreply, socket}
  end

  def handle_event("send_chat", %{"chat_input" => message}, socket) do
    if socket.assigns.chat_loading do
      {:noreply, socket}
    else
      do_agent_chat(socket, message)
    end
  end

  def handle_event("accept_edit", _params, socket) do
    case socket.assigns.pending_edit do
      nil ->
        {:noreply, socket}

      %{proposal_id: proposal_id} when is_binary(proposal_id) ->
        do_accept_edit(socket, proposal_id)

      _pending_without_proposal ->
        {:noreply, put_flash(socket, :error, "No saved proposal to apply")}
    end
  end

  def handle_event("reject_edit", _params, socket) do
    case socket.assigns.pending_edit do
      nil ->
        {:noreply, socket}

      %{proposal_id: proposal_id} when is_binary(proposal_id) ->
        do_reject_edit(socket, proposal_id)

      _pending_without_proposal ->
        {:noreply, put_flash(socket, :error, "No saved proposal to reject")}
    end
  end

  def handle_event("quick_action", %{"text" => text}, socket) do
    {:noreply, assign(socket, chat_input: text)}
  end

  def handle_event("clear_conversation", _params, socket) do
    if socket.assigns.chat_loading do
      {:noreply, put_flash(socket, :error, "Cannot clear while agent is running")}
    else
      {:noreply,
       assign(socket,
         pending_edit: nil,
         agent_events: [],
         streaming_tokens: ""
       )}
    end
  end

  def handle_event("cancel_pipeline", _params, socket) do
    case cancel_agent_run(socket.assigns.current_run_id) do
      {:ok, canceled_run} ->
        unsubscribe_run(socket.assigns.current_run_id)

        {:noreply,
         socket
         |> assign_cancelled_chat(canceled_run)
         |> put_flash(:info, "Agent run canceled.")}

      {:error, :terminal_run} ->
        unsubscribe_run(socket.assigns.current_run_id)

        {:noreply,
         socket
         |> assign_cancelled_chat(socket.assigns.current_run)
         |> put_flash(:info, "Agent run already finished.")}

      {:error, reason} ->
        Logger.warning("Failed to cancel API agent run: #{inspect(reason)}")
        {:noreply, put_flash(socket, :error, "Could not cancel the agent run.")}
    end
  end

  # ── Agent Pipeline handle_info ────────────────────────────────────────

  @impl true
  def handle_info({:agent_run_started, %{run_id: run_id, run_type: _type}}, socket) do
    if old_run = socket.assigns.current_run_id do
      Phoenix.PubSub.unsubscribe(Blackboex.PubSub, "run:#{old_run}")
    end

    Phoenix.PubSub.subscribe(Blackboex.PubSub, "run:#{run_id}")
    run = AgentConversations.get_run(run_id)

    handler_file = Enum.find(socket.assigns.files, &(&1.path == "/src/handler.ex"))

    {:noreply,
     socket
     |> assign(
       current_run_id: run_id,
       current_run: run,
       chat_loading: true,
       pipeline_status: :generating,
       streaming_tokens: "",
       selected_file: handler_file || socket.assigns.selected_file
     )
     |> recompute_editor_content()
     |> push_patch(to: edit_tab_path(socket, "chat"))}
  end

  def handle_info({:agent_streaming, %{delta: delta} = payload}, socket) do
    if active_agent_event?(socket, payload) do
      socket = maybe_switch_file_for_streaming(socket, payload)
      {:noreply, apply_streaming_delta(socket, delta)}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:agent_action, %{tool: tool_name, args: args} = payload}, socket) do
    if active_agent_event?(socket, payload) do
      handle_agent_action(socket, tool_name, args)
    else
      {:noreply, socket}
    end
  end

  def handle_info({:agent_action, %{tool: tool_name} = payload}, socket) do
    if active_agent_event?(socket, payload) do
      status = H.agent_tool_to_status(tool_name)

      {:noreply,
       socket
       |> assign(pipeline_status: status)
       |> auto_select_file_for_step(status)}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:tool_started, %{tool: tool_name} = payload}, socket) do
    if active_agent_event?(socket, payload) do
      status = H.agent_tool_to_status(tool_name)

      {:noreply,
       socket
       |> assign(pipeline_status: status)
       |> auto_select_file_for_step(status)}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:step_started, %{step: step} = payload}, socket) do
    if active_agent_event?(socket, payload) do
      status = H.pipeline_step_to_status(step)

      socket =
        if status in [:compiling, :formatting, :linting, :fixing] do
          refresh_files_from_db(socket)
        else
          socket
        end

      {:noreply,
       socket
       |> assign(pipeline_status: status, streaming_tokens: "")
       |> auto_select_file_for_step(status)
       |> recompute_editor_content()}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:step_completed, %{step: step} = payload}, socket) do
    if active_agent_event?(socket, payload) do
      socket =
        if step in [:compiling, :formatting, :linting, :fixing_compilation, :fixing_lint] do
          refresh_files_from_db(socket)
        else
          socket
        end

      socket =
        socket
        |> assign(streaming_tokens: "")
        |> maybe_update_code_from_step(payload)
        |> recompute_editor_content()

      {:noreply, socket}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:step_failed, payload}, socket) do
    if active_agent_event?(socket, payload) do
      {:noreply, assign(socket, streaming_tokens: "")}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:tool_result, %{tool: tool_name, success: success} = payload}, socket) do
    if active_agent_event?(socket, payload) do
      content = Map.get(payload, :content, "")
      now = DateTime.utc_now()
      seq = length(socket.assigns.agent_events)

      event = %{
        type: :tool_result,
        tool: tool_name,
        success: success,
        content: content,
        timestamp: now,
        id: seq
      }

      socket =
        socket
        |> assign(agent_events: socket.assigns.agent_events ++ [event])
        |> apply_result_to_editor(tool_name, success, content)

      {:noreply, socket}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:guardrail_triggered, %{type: type} = payload}, socket) do
    if active_agent_event?(socket, payload) do
      {:noreply, put_flash(socket, :error, "Agent limit reached: #{type}")}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:agent_completed, %{run_id: run_id} = payload}, socket) do
    if active_run_id?(socket, run_id) do
      handle_agent_completed(socket, run_id, payload)
    else
      {:noreply, socket}
    end
  end

  def handle_info({:manifest_ready, %{manifest: manifest_files} = payload}, socket)
      when is_list(manifest_files) do
    if active_run_payload?(socket, payload) do
      files = merge_virtual_manifest_files(socket.assigns.files, manifest_files)

      {:noreply,
       assign(socket,
         files: files,
         pipeline_status: "Planning complete: #{length(manifest_files)} files"
       )}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:file_started, %{path: path} = payload}, socket) do
    if active_run_payload?(socket, payload) do
      files = ensure_virtual_file(socket.assigns.files, path)
      file = Enum.find(files, &(&1.path == path))

      {:noreply,
       assign(socket,
         files: files,
         selected_file: file,
         streaming_tokens: "",
         editor_live_content: nil,
         pipeline_status: "Generating #{path}..."
       )}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:file_completed, %{path: path} = payload}, socket) do
    if active_run_payload?(socket, payload) do
      file = Enum.find(socket.assigns.files, &(&1.path == path))

      {:noreply,
       assign(socket,
         selected_file: file || socket.assigns.selected_file,
         streaming_tokens: "",
         editor_live_content: nil,
         pipeline_status: "Completed #{path}"
       )}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:agent_failed, %{error: error, run_id: run_id}}, socket) do
    if active_run_id?(socket, run_id) do
      Phoenix.PubSub.unsubscribe(Blackboex.PubSub, "run:#{run_id}")

      api = Apis.get_api(socket.assigns.org.id, socket.assigns.api.id)
      refreshed_api = api || socket.assigns.api

      failed_run =
        case AgentConversations.get_run(run_id) do
          nil -> socket.assigns.current_run
          run -> run
        end

      {:noreply,
       socket
       |> assign(
         api: refreshed_api,
         chat_loading: false,
         current_run_id: nil,
         current_run: failed_run,
         pipeline_status: nil,
         streaming_tokens: "",
         generation_status: refreshed_api.generation_status
       )
       |> put_flash(:error, "Agent failed: #{error}")}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:agent_message, %{role: "assistant", content: content}}, socket) do
    seq = length(socket.assigns.agent_events)

    event = %{
      type: :message,
      role: "assistant",
      content: content,
      timestamp: DateTime.utc_now(),
      id: seq
    }

    {:noreply, assign(socket, agent_events: socket.assigns.agent_events ++ [event])}
  end

  def handle_info({:agent_message, _payload}, socket), do: {:noreply, socket}
  def handle_info({:agent_started, _payload}, socket), do: {:noreply, socket}

  # ── Private Helpers (socket-dependent) ───────────────────────────────

  defp handle_agent_action(socket, tool_name, args) do
    now = DateTime.utc_now()
    seq = length(socket.assigns.agent_events)
    normalized_args = H.normalize_tool_input(args)
    event = %{type: :tool_call, tool: tool_name, args: normalized_args, timestamp: now, id: seq}

    status = H.agent_tool_to_status(tool_name)

    socket =
      socket
      |> assign(
        pipeline_status: status,
        agent_events: socket.assigns.agent_events ++ [event],
        streaming_tokens: ""
      )
      |> auto_select_file_for_step(status)
      |> apply_action_to_editor(tool_name, args)
      |> recompute_editor_content()

    {:noreply, socket}
  end

  defp handle_agent_completed(socket, run_id, payload) do
    code = Map.get(payload, :code)
    test_code = Map.get(payload, :test_code)
    summary = Map.get(payload, :summary)
    proposal_id = Map.get(payload, :proposal_id)

    Phoenix.PubSub.unsubscribe(Blackboex.PubSub, "run:#{run_id}")

    api = Apis.get_api(socket.assigns.org.id, socket.assigns.api.id)
    refreshed_api = api || socket.assigns.api

    completed_run =
      case AgentConversations.get_run(run_id) do
        nil -> socket.assigns.current_run
        run -> run
      end

    files = Apis.list_files_with_virtual(refreshed_api)
    selected_file = Enum.find(files, &(&1.path == "/src/handler.ex"))

    socket =
      socket
      |> assign(
        api: refreshed_api,
        chat_loading: false,
        current_run_id: nil,
        current_run: completed_run,
        streaming_tokens: "",
        pipeline_status: nil,
        generation_status: refreshed_api.generation_status,
        versions: Apis.list_versions(refreshed_api.id),
        validation_report: H.restore_validation_report(refreshed_api.validation_report),
        test_summary: H.derive_test_summary(refreshed_api.validation_report),
        files: files,
        selected_file: selected_file
      )

    effective_code = code || socket.assigns.code
    effective_test_code = test_code || socket.assigns.test_code

    if effective_code != "" and effective_code != nil do
      handle_agent_code_completed(
        socket,
        proposal_id,
        run_id,
        effective_code,
        effective_test_code,
        summary,
        refreshed_api
      )
    else
      {:noreply, put_flash(socket, :info, summary || "Agent completed")}
    end
  end

  defp shared_shell_assigns(assigns) do
    Map.take(assigns, [
      :api,
      :versions,
      :selected_version,
      :generation_status,
      :validation_report,
      :test_summary,
      :command_palette_open,
      :command_palette_query,
      :command_palette_selected
    ])
  end

  defp resolve_agent_state(api_id) do
    case AgentConversations.get_conversation_by_api(api_id) do
      nil -> {nil, nil}
      conv -> find_active_run(conv)
    end
  end

  defp load_conversation_events(nil), do: {[], nil}

  defp load_conversation_events(agent_conversation) do
    case AgentConversations.list_runs(agent_conversation.id, limit: 1) do
      [latest_run | _] ->
        events =
          AgentConversations.list_events(latest_run.id)
          |> Enum.map(&H.event_to_display/1)
          |> Enum.reject(&is_nil/1)

        {events, latest_run}

      [] ->
        {[], nil}
    end
  end

  defp find_active_run(conv) do
    active_run =
      AgentConversations.list_runs(conv.id, limit: 1)
      |> Enum.find(&(&1.status == "running"))

    if active_run,
      do: Phoenix.PubSub.subscribe(Blackboex.PubSub, "run:#{active_run.id}")

    {conv, active_run && active_run.id}
  end

  defp do_accept_edit(socket, proposal_id) do
    org_id = socket.assigns.org.id
    user_id = socket.assigns.current_scope.user.id

    case Apis.accept_edit_proposal(org_id, proposal_id, %{user_id: user_id}) do
      {:ok, _result} ->
        refreshed_api = Apis.get_api(org_id, socket.assigns.api.id) || socket.assigns.api
        files = Apis.list_files_with_virtual(refreshed_api)
        selected_file = select_after_reload(files, socket.assigns.selected_file)

        {:noreply,
         socket
         |> assign(
           api: refreshed_api,
           code: files_content(files, "source"),
           test_code: files_content(files, "test"),
           pending_edit: nil,
           chat_loading: false,
           pipeline_status: nil,
           current_run_id: nil,
           streaming_tokens: "",
           editor_live_content: nil,
           files: files,
           selected_file: selected_file,
           versions: Apis.list_versions(refreshed_api.id),
           validation_report: H.restore_validation_report(refreshed_api.validation_report),
           test_summary: H.derive_test_summary(refreshed_api.validation_report)
         )
         |> put_flash(:info, "Change applied")}

      {:error, {:terminal_state, _status}} ->
        {:noreply,
         socket
         |> assign(pending_edit: nil)
         |> put_flash(:error, "This proposal was already resolved")}

      {:error, _reason} ->
        {:noreply, put_flash(socket, :error, "Could not apply proposal")}
    end
  end

  defp do_reject_edit(socket, proposal_id) do
    org_id = socket.assigns.org.id
    user_id = socket.assigns.current_scope.user.id

    case Apis.reject_edit_proposal(org_id, proposal_id, %{user_id: user_id}) do
      {:ok, _proposal} ->
        {:noreply,
         socket
         |> assign(pending_edit: nil)
         |> assign(editor_live_content: nil)
         |> put_flash(:info, "Change rejected")}

      {:error, {:terminal_state, _status}} ->
        {:noreply,
         socket
         |> assign(pending_edit: nil)
         |> put_flash(:error, "This proposal was already resolved")}

      {:error, _reason} ->
        {:noreply, put_flash(socket, :error, "Could not reject proposal")}
    end
  end

  defp do_agent_chat(socket, message) do
    api = socket.assigns.api
    scope = socket.assigns.current_scope
    agent_scope = Map.put(scope, :organization, socket.assigns.org)

    case Blackboex.Agent.start_edit(api, agent_scope, message) do
      {:ok, _api_id} ->
        user_msg = %{"role" => "user", "content" => message}

        {:noreply,
         socket
         |> assign(
           chat_loading: true,
           chat_input: "",
           streaming_tokens: "",
           agent_events:
             socket.assigns.agent_events ++
               [
                 %{
                   type: :message,
                   role: "user",
                   content: user_msg["content"],
                   timestamp: DateTime.utc_now(),
                   id: length(socket.assigns.agent_events)
                 }
               ]
         )}

      {:error, reason} ->
        Logger.warning("Failed to start agent edit: #{inspect(reason)}")
        {:noreply, put_flash(socket, :error, "Failed to start agent")}
    end
  end

  defp handle_agent_code_completed(socket, proposal_id, run_id, code, test_code, summary, _api) do
    assistant_msg = %{"role" => "assistant", "content" => summary || "Code updated successfully"}
    completion_event = %{type: :message, role: "assistant", content: assistant_msg["content"]}
    socket = assign(socket, agent_events: socket.assigns.agent_events ++ [completion_event])

    proposal = load_completion_proposal(socket.assigns.org.id, proposal_id, run_id)

    cond do
      proposal ->
        {:noreply,
         socket
         |> assign(pending_edit: proposal_to_pending_edit(proposal, socket.assigns.files))
         |> put_flash(:info, summary || "Code ready for review")}

      socket.assigns.code != "" ->
        {:noreply, put_flash(socket, :error, "Agent completed but no saved proposal was found")}

      true ->
        test_code = test_code || ""

        {:noreply,
         socket
         |> assign(code: code, test_code: test_code)
         |> put_flash(:info, summary || "Code generated successfully")}
    end
  end

  defp load_pending_edit(api, files) do
    api
    |> Apis.list_pending_edit_proposals()
    |> List.first()
    |> case do
      nil -> nil
      proposal -> proposal_to_pending_edit(proposal, files)
    end
  end

  defp load_completion_proposal(org_id, proposal_id, run_id) do
    with nil <- pending_proposal_by_id(org_id, proposal_id) do
      pending_proposal_by_run(org_id, run_id)
    end
  end

  defp pending_proposal_by_id(_org_id, nil), do: nil

  defp pending_proposal_by_id(org_id, proposal_id) do
    case Apis.get_edit_proposal(org_id, proposal_id) do
      %{status: "pending"} = proposal -> proposal
      _ -> nil
    end
  end

  defp pending_proposal_by_run(org_id, run_id) do
    case Apis.get_edit_proposal_by_run(org_id, run_id) do
      %{status: "pending"} = proposal -> proposal
      _ -> nil
    end
  end

  defp proposal_to_pending_edit(proposal, current_files) do
    proposed_files = Enum.map(proposal.files, &normalize_proposed_file/1)
    source_code = proposed_files |> Enum.filter(&(&1.file_type == "source")) |> files_content()
    test_code = proposed_files |> Enum.filter(&(&1.file_type == "test")) |> files_content()
    primary_source = Enum.find(proposed_files, &(&1.path == "/src/handler.ex"))
    current_source = Enum.find(current_files, &(&1.path == "/src/handler.ex"))

    %{
      proposal_id: proposal.id,
      code: source_code,
      test_code: test_code,
      diff:
        DiffEngine.compute_diff(
          file_content(current_source),
          file_content(primary_source)
        ),
      test_diff: [],
      files_changed: files_changed_from_proposal(current_files, proposed_files),
      explanation: proposal.summary || "Agent completed",
      instruction: proposal.summary,
      validation: H.restore_validation_report(proposal.validation_metadata)
    }
  end

  defp files_changed_from_proposal(current_files, proposed_files) do
    proposed_files
    |> Enum.map(fn proposed_file ->
      current_file = Enum.find(current_files, &(&1.path == proposed_file.path))
      old_content = file_content(current_file)
      new_content = file_content(proposed_file)

      %{
        path: proposed_file.path,
        content: new_content,
        diff: DiffEngine.compute_diff(old_content, new_content),
        changed: old_content != new_content
      }
    end)
    |> Enum.filter(& &1.changed)
  end

  defp normalize_proposed_file(file) do
    path = file[:path] || file["path"]

    %{
      path: path,
      content: file[:content] || file["content"] || "",
      file_type: file[:file_type] || file["file_type"] || infer_file_type(path)
    }
  end

  defp select_after_reload(files, nil), do: Enum.find(files, &(&1.path == "/src/handler.ex"))

  defp select_after_reload(files, selected_file) do
    selected_path = selected_file && selected_file.path

    Enum.find(files, &(&1.path == selected_path)) ||
      Enum.find(files, &(&1.path == "/src/handler.ex")) ||
      List.first(files)
  end

  defp files_content(files, file_type) do
    files
    |> Enum.filter(&(&1.file_type == file_type))
    |> files_content()
  end

  defp files_content(files) do
    files
    |> Enum.map_join("\n\n", &file_content/1)
  end

  defp file_content(nil), do: ""
  defp file_content(%{content: content}) when is_binary(content), do: content
  defp file_content(_file), do: ""

  defp infer_file_type(path) when is_binary(path) do
    cond do
      String.starts_with?(path, "/test") -> "test"
      String.ends_with?(path, ".md") -> "doc"
      true -> "source"
    end
  end

  defp infer_file_type(_path), do: "source"

  defp merge_virtual_manifest_files(files, manifest_files) do
    Enum.reduce(manifest_files, files, fn manifest_file, acc ->
      case manifest_path(manifest_file) do
        path when is_binary(path) -> ensure_virtual_file(acc, path)
        _ -> acc
      end
    end)
  end

  defp manifest_path(file) when is_map(file), do: file[:path] || file["path"]
  defp manifest_path(_file), do: nil

  defp ensure_virtual_file(files, path) when is_binary(path) do
    if Enum.any?(files, &(&1.path == path)) do
      files
    else
      files ++ [virtual_file(path)]
    end
  end

  defp ensure_virtual_file(files, _path), do: files

  defp virtual_file(path) do
    %{
      path: path,
      content: "# Generating...\n",
      file_type: infer_file_type(path),
      read_only: true
    }
  end

  defp maybe_update_code_from_step(socket, %{code: code}) when is_binary(code) do
    assign(socket, code: code)
  end

  defp maybe_update_code_from_step(socket, %{test_code: test_code}) when is_binary(test_code) do
    assign(socket, test_code: test_code)
  end

  defp maybe_update_code_from_step(socket, %{step: :generating_docs, content: doc})
       when is_binary(doc) do
    files =
      Enum.map(socket.assigns.files, fn
        %{path: "/README.md"} = f -> %{f | content: doc}
        f -> f
      end)

    assign(socket, files: files)
  end

  defp maybe_update_code_from_step(socket, _payload), do: socket

  defp apply_action_to_editor(socket, "compile_code", %{"code" => code}) do
    assign(socket, code: code)
  end

  defp apply_action_to_editor(socket, "run_tests", %{"code" => code, "test_code" => test_code}) do
    assign(socket, code: code, test_code: test_code)
  end

  defp apply_action_to_editor(socket, "submit_code", %{"code" => code} = args) do
    test_code = Map.get(args, "test_code", socket.assigns.test_code)
    assign(socket, code: code, test_code: test_code)
  end

  defp apply_action_to_editor(socket, _tool, _args), do: socket

  defp apply_result_to_editor(socket, "generate_tests", true, content) when is_binary(content) do
    assign(socket, test_code: content)
  end

  defp apply_result_to_editor(socket, _tool, _success, _content), do: socket

  defp recompute_editor_content(socket) do
    a = socket.assigns
    content = resolve_editor_content(a)
    assign(socket, editor_live_content: content)
  end

  defp resolve_editor_content(%{chat_loading: false}), do: nil

  defp resolve_editor_content(assigns) do
    path = assigns.selected_file && assigns.selected_file.path
    target = H.streaming_target(assigns.pipeline_status, path)
    resolve_for_target(target, assigns)
  end

  defp resolve_for_target(target, assigns)
       when target in [:streaming_source, :streaming_test, :streaming_doc] do
    if assigns.streaming_tokens != "" do
      H.strip_code_fences(assigns.streaming_tokens)
    else
      static_content_for(target, assigns)
    end
  end

  defp resolve_for_target(:source, assigns), do: assigns.code
  defp resolve_for_target(:test, assigns), do: assigns.test_code
  defp resolve_for_target(:doc, assigns), do: selected_file_content(assigns)
  defp resolve_for_target(_, _assigns), do: nil

  defp static_content_for(:streaming_source, assigns), do: assigns.code
  defp static_content_for(:streaming_test, assigns), do: assigns.test_code
  defp static_content_for(:streaming_doc, assigns), do: selected_file_content(assigns)

  defp selected_file_content(assigns),
    do: (assigns.selected_file && assigns.selected_file.content) || ""

  defp refresh_files_from_db(socket) do
    api = Blackboex.Repo.reload!(socket.assigns.api)
    files = Apis.list_files_with_virtual(api)
    current_path = socket.assigns.selected_file && socket.assigns.selected_file.path
    selected = Enum.find(files, &(&1.path == current_path))
    handler = Enum.find(files, &(&1.path == "/src/handler.ex"))
    test_file = Enum.find(files, &(&1.path == "/test/handler_test.ex"))

    assign(socket,
      api: api,
      files: files,
      selected_file: selected || socket.assigns.selected_file,
      code: (handler && handler.content) || socket.assigns.code,
      test_code: (test_file && test_file.content) || socket.assigns.test_code
    )
  end

  defp auto_select_file_for_step(socket, status)
       when status in [:generating, :compiling, :formatting, :linting] do
    file = Enum.find(socket.assigns.files, &(&1.path == "/src/handler.ex"))
    if file, do: assign(socket, selected_file: file), else: socket
  end

  defp auto_select_file_for_step(socket, status)
       when status in [:generating_tests, :running_tests] do
    file = Enum.find(socket.assigns.files, &(&1.path == "/test/handler_test.ex"))
    if file, do: assign(socket, selected_file: file), else: socket
  end

  defp auto_select_file_for_step(socket, :generating_docs) do
    file = Enum.find(socket.assigns.files, &(&1.path == "/README.md"))
    if file, do: assign(socket, selected_file: file), else: socket
  end

  defp auto_select_file_for_step(socket, _status), do: socket

  defp maybe_switch_file_for_streaming(socket, payload) do
    streaming_path = Map.get(payload, :path)
    selected_path = socket.assigns.selected_file && socket.assigns.selected_file.path

    if is_nil(streaming_path) or streaming_path == selected_path do
      socket
    else
      files = socket.assigns.files
      file = Enum.find(files, &(&1.path == streaming_path))

      if file do
        assign(socket,
          selected_file: file,
          streaming_tokens: "",
          editor_live_content: nil
        )
      else
        socket
      end
    end
  end

  defp apply_streaming_delta(socket, delta) do
    new_tokens = socket.assigns.streaming_tokens <> delta
    socket = assign(socket, streaming_tokens: new_tokens)

    if socket.assigns.pipeline_status == :fixing do
      socket
    else
      assign(socket, editor_live_content: H.strip_code_fences(new_tokens))
    end
  end

  defp edit_tab_path(socket, tab) do
    "/apis/#{socket.assigns.api.id}/edit/#{tab}"
  end

  defp get_selected_content(socket) do
    case socket.assigns.selected_file do
      %{content: content} when is_binary(content) -> content
      _ -> ""
    end
  end

  defp cancel_agent_run(nil), do: {:error, :missing_run}

  defp cancel_agent_run(run_id) do
    case AgentConversations.get_run(run_id) do
      nil -> {:error, :missing_run}
      run -> AgentConversations.cancel_run(run)
    end
  end

  defp active_run_id?(socket, run_id) do
    not is_nil(run_id) and socket.assigns.current_run_id == run_id
  end

  defp active_run_payload?(socket, payload) when is_map(payload) do
    run_id = Map.get(payload, :run_id) || Map.get(payload, "run_id")
    active_run_id?(socket, run_id)
  end

  defp active_agent_event?(socket, payload) when is_map(payload) do
    case socket.assigns.current_run_id do
      nil ->
        false

      current_run_id ->
        event_run_id = Map.get(payload, :run_id) || Map.get(payload, "run_id")
        is_nil(event_run_id) or event_run_id == current_run_id
    end
  end

  defp active_agent_event?(_socket, _payload), do: false

  defp assign_cancelled_chat(socket, canceled_run) do
    assign(socket,
      pipeline_status: nil,
      chat_loading: false,
      streaming_tokens: "",
      editor_live_content: nil,
      pre_edit_code: nil,
      current_run_id: nil,
      current_run: canceled_run
    )
  end

  defp unsubscribe_run(nil), do: :ok

  defp unsubscribe_run(run_id) do
    Phoenix.PubSub.unsubscribe(Blackboex.PubSub, "run:#{run_id}")
  end

  @spec resolve_llm_context(map() | nil, map()) :: {boolean(), String.t() | nil}
  defp resolve_llm_context(_org, %{project_id: nil}), do: {false, nil}

  defp resolve_llm_context(nil, _api), do: {false, nil}

  defp resolve_llm_context(org, %{project_id: project_id}) do
    configured? = match?({:ok, _key}, ProjectEnvVars.get_llm_key(project_id, :anthropic))

    url =
      case Projects.get_project(org.id, project_id) do
        nil -> nil
        project -> ~p"/orgs/#{org.slug}/projects/#{project.slug}/integrations"
      end

    {configured?, url}
  end
end
