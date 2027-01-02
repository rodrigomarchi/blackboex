defmodule BlackboexWeb.FlowLive.Edit do
  @moduledoc """
  Full-screen flow editor with Drawflow canvas.
  Mounts the Drawflow JS library via phx-hook and communicates
  graph state as JSON over the LiveView socket.
  """

  use BlackboexWeb, :live_view

  on_mount {BlackboexWeb.Hooks.ConfirmDialog, __MODULE__}

  @behaviour BlackboexWeb.Hooks.ConfirmDialog

  on_mount BlackboexWeb.Hooks.PlanReview
  on_mount BlackboexWeb.FlowLive.Debug

  require Logger

  alias Blackboex.AgentConversations
  alias Blackboex.Apis
  alias Blackboex.ArtifactProposals
  alias Blackboex.FlowAgent
  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutor
  alias Blackboex.FlowExecutor.BlackboexFlow
  alias Blackboex.Flows
  alias Blackboex.Flows.SampleInput
  alias Blackboex.FlowSchedules
  alias Blackboex.Interfaces
  alias Blackboex.Knowledge
  alias Blackboex.LLM
  alias Blackboex.Policy
  alias Blackboex.Tables
  alias BlackboexWeb.Components.FlowEditor.TableProperties
  alias BlackboexWeb.Components.Tables.FilterRows
  alias BlackboexWeb.FileUploads
  alias BlackboexWeb.FlowLive.Debug
  alias BlackboexWeb.FlowLive.EditHelpers
  alias BlackboexWeb.FlowLive.ExecutionGraphMerger
  alias BlackboexWeb.FlowLive.RunFiles
  alias BlackboexWeb.Helpers.AgentChat
  alias BlackboexWeb.Hooks.PlanReview

  import BlackboexWeb.Components.Editor.ArtifactReviewBar
  import BlackboexWeb.Components.FlowEditor.AutomationDrawer
  import BlackboexWeb.Components.FlowEditor.CanvasToolbar
  import BlackboexWeb.Components.FlowEditor.ExecutionsDrawer
  import BlackboexWeb.Components.FlowEditor.FlowChatDrawer
  import BlackboexWeb.Components.FlowEditor.FlowHeader
  import BlackboexWeb.Components.FlowEditor.JsonPreviewModal
  import BlackboexWeb.Components.FlowEditor.NodePalette
  import BlackboexWeb.Components.FlowEditor.PropertiesDrawer
  import BlackboexWeb.Components.FlowEditor.ReviewDrawer
  import BlackboexWeb.Components.FlowEditor.RunDrawer
  import BlackboexWeb.Components.FlowEditor.StepTestDrawer
  import BlackboexWeb.Components.FlowEditor.VersionsDrawer
  import BlackboexWeb.Components.Shared.Pager, only: [read_page: 1]
  import BlackboexWeb.FlowLive.EditHelpers, only: [history_path: 1, history_path: 3]

  @chat_message_cap 200
  # UI safety net: if no terminal broadcast arrives, reset chat_loading so the
  # user isn't stuck with a phantom spinner.

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    scope = socket.assigns.current_scope

    case Flows.get_project_flow(scope.project.id, id) do
      nil ->
        {:ok,
         socket
         |> put_flash(:error, "Flow not found.")
         |> push_navigate(to: project_path(scope, "/flows"))}

      flow ->
        active_run_id = AgentChat.follow(socket, :flow, flow.id)
        pending_proposal = AgentChat.pending_review(flow)
        flow = flow_with_pending_payload(flow, pending_proposal)

        org_flows =
          flow.project_id
          |> Flows.list_for_project()
          |> Enum.filter(&(&1.id != flow.id && &1.status in ~w(draft active)))
          |> Enum.map(&%{id: &1.id, name: &1.name, description: &1.description})

        chat_messages = AgentChat.messages(:flow, flow.id, @chat_message_cap)

        llm_configured? = LLM.configured?(flow.project_id)

        {:ok,
         socket
         |> push_event("editor_opened", %{})
         |> assign(
           flow: flow,
           page_title: flow.name,
           node_types: EditHelpers.node_types(),
           org_flows: org_flows,
           tables: [],
           collections: [],
           tools: [],
           sub_flow_schema: [],
           save_status: nil,
           after_save: nil,
           selected_node: nil,
           properties_tab: "settings",
           show_json_modal: false,
           json_preview: "",
           show_run_drawer: false,
           run_input: "{}",
           run_fields: [],
           run_error: nil,
           running: false,
           run_task_ref: nil,
           drawer_expanded: false,
           show_automation_drawer: false,
           webhook_secret: nil,
           schedules: [],
           interfaces: %{},
           project_path: project_path(scope, ""),
           show_executions_drawer: false,
           history: nil,
           selected_execution: nil,
           shown_execution: nil,
           execution_definition: nil,
           execution_version: nil,
           expanded_exec_node: nil,
           executions_drawer_expanded: false,
           chat_open: active_run_id != nil,
           chat_messages: chat_messages,
           chat_input: "",
           chat_loading: active_run_id != nil,
           current_run_id: active_run_id,
           current_stream: nil,
           current_stream_mode: nil,
           chat_doing: nil,
           pending_proposal: pending_proposal,
           plan_first: false,
           pending_plan: PlanReview.pending(:flow, flow.id),
           llm_configured?: llm_configured?,
           spending_warnings: LLM.spending_warnings(scope.project, flow),
           configure_url: project_path(scope, "/settings/integrations")
         )}
    end
  end

  defp flow_subject(flow) do
    %{
      type: :flow,
      id: flow.id,
      organization_id: flow.organization_id,
      project_id: flow.project_id
    }
  end

  # ── handle_params ────────────────────────────────────────────────────────

  @impl true
  def handle_params(%{"execution" => exec_id}, _uri, socket) do
    if socket.assigns.selected_execution && socket.assigns.selected_execution.id == exec_id do
      {:noreply, assign(socket, show_executions_drawer: true)}
    else
      org = socket.assigns.current_scope.organization

      case FlowExecutions.get_execution_for_org(org.id, exec_id) do
        %{flow_id: flow_id} = execution when flow_id == socket.assigns.flow.id ->
          # The flow as it was that time: it may have changed since
          definition = FlowExecutions.definition(execution.id) || socket.assigns.flow.definition

          {:noreply,
           socket
           |> Debug.close()
           |> close_panels()
           |> assign(
             selected_execution: execution,
             shown_execution: FlowExecutions.hide_secrets(execution),
             execution_definition: definition,
             execution_version: Flows.version_number(socket.assigns.flow, definition),
             expanded_exec_node: nil,
             show_executions_drawer: true
           )
           |> show_execution()}

        _not_of_this_flow ->
          {:noreply, push_patch(socket, to: EditHelpers.edit_path(socket))}
      end
    end
  end

  def handle_params(%{"history" => filter} = params, _uri, socket) do
    {:noreply,
     socket
     |> leave_execution()
     |> Debug.close()
     |> close_panels()
     |> load_history(filter, read_page(params["page"]))
     |> assign(show_executions_drawer: true)}
  end

  def handle_params(_params, _uri, socket),
    do: {:noreply, socket |> leave_execution() |> assign(show_executions_drawer: false)}

  # The canvas becomes the execution: the steps with their results, and the data between them
  defp show_execution(%{assigns: %{shown_execution: execution}} = socket) do
    nodes = Enum.map(execution.node_executions, &node_execution_to_map/1)
    data = %{input: execution.input, output: execution.output}

    push_event(socket, "load_execution_view", %{
      definition: ExecutionGraphMerger.merge(socket.assigns.execution_definition, nodes, data),
      nodes: nodes
    })
  end

  # One panel at a time: two of them cover the canvas
  defp close_panels(socket) do
    socket
    |> leave_step()
    |> assign(
      show_run_drawer: false,
      show_automation_drawer: false,
      webhook_secret: nil,
      show_executions_drawer: false
    )
  end

  # The canvas forgets the step too. If not, a click in the same step does not open it again
  defp leave_step(%{assigns: %{selected_node: nil}} = socket), do: socket

  defp leave_step(socket) do
    socket
    |> assign(selected_node: nil, drawer_expanded: false)
    |> push_event("unselect_node", %{})
  end

  # The address too: a page that loads again does not open the execution
  defp back_to_flow(%{assigns: %{selected_execution: nil}} = socket), do: socket

  defp back_to_flow(socket),
    do: socket |> leave_execution() |> push_patch(to: EditHelpers.edit_path(socket))

  defp leave_execution(%{assigns: %{selected_execution: nil}} = socket), do: socket

  defp leave_execution(socket) do
    socket
    |> assign(
      selected_execution: nil,
      shown_execution: nil,
      execution_definition: nil,
      expanded_exec_node: nil,
      rerun: nil
    )
    |> push_event("clear_execution_view", %{})
  end

  defp load_history(socket, filter, page) do
    flow_id = socket.assigns.flow.id
    filter = if filter in FlowExecutions.history_filters(), do: filter, else: "all"
    counts = FlowExecutions.count_executions_for_flow(flow_id)
    pages = FlowExecutions.pages(counts[filter])
    page = min(page, pages)

    assign(socket,
      history: %{
        filter: filter,
        page: page,
        pages: pages,
        counts: counts,
        executions: FlowExecutions.list_executions_for_flow(flow_id, filter, page)
      }
    )
  end

  # ── Save ─────────────────────────────────────────────────────────────────

  @impl true
  def handle_event("save_definition", %{"definition" => definition}, socket) do
    definition = EditHelpers.merge_node_data(definition, socket.assigns.selected_node)

    if socket.assigns.pending_proposal do
      update_pending_flow_proposal(socket, definition)
    else
      persist_flow_definition(socket, definition)
    end
  end

  @impl true
  def handle_event("request_save", _params, socket) do
    {:noreply,
     socket
     |> assign(save_status: :saving, after_save: nil)
     |> push_event("export_definition", %{})}
  end

  # The canvas says when it has a change that is not saved, and when it has no more
  @impl true
  # The code of the canvas arrives after the page, and it does not hear what the page said before
  def handle_event("canvas_opened", _params, socket) do
    if socket.assigns.selected_execution,
      do: {:noreply, show_execution(socket)},
      else: {:noreply, socket}
  end

  def handle_event("canvas_changed", %{"unsaved" => unsaved}, socket) do
    status =
      case {unsaved, socket.assigns.save_status} do
        {true, _before} -> :unsaved
        {false, :unsaved} -> nil
        {false, before} -> before
      end

    {:noreply, assign(socket, save_status: status)}
  end

  # What runs is the flow that is saved, so these save first what the person sees
  @impl true
  def handle_event(
        event,
        params,
        %{assigns: %{save_status: :unsaved, pending_proposal: nil}} = socket
      )
      when event in ~w(open_run_drawer execute_test_run activate_flow) do
    {:noreply,
     socket
     |> assign(save_status: :saving, after_save: {event, params})
     |> push_event("export_definition", %{})}
  end

  # ── Chat ─────────────────────────────────────────────────────────────────

  @impl true
  def handle_event("toggle_chat", _params, socket) do
    {:noreply, assign(socket, chat_open: !socket.assigns.chat_open)}
  end

  @impl true
  def handle_event("chat_input_change", params, socket) do
    message = get_in(params, ["message"]) || get_in(params, ["chat", "message"]) || ""
    {:noreply, assign(socket, chat_input: message)}
  end

  @impl true
  def handle_event("send_chat", params, socket) do
    message =
      (get_in(params, ["message"]) || get_in(params, ["chat", "message"]) || "")
      |> String.trim()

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
          {:ok, %{flow: flow, tests: tests}} ->
            fixed = socket.assigns.review && socket.assigns.review.fix

            {:noreply,
             socket
             |> Debug.close()
             |> assign(flow: flow, pending_proposal: nil)
             |> offer_run_again(fixed)
             |> push_event("flow_chat:reload_definition", %{definition: flow.definition})
             |> AgentChat.decided(:accepted)
             |> put_flash(:info, applied(tests))}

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
            flow =
              Flows.get_flow(scope.organization.id, socket.assigns.flow.id) || socket.assigns.flow

            {:noreply,
             socket
             |> Debug.close()
             |> assign(flow: flow, pending_proposal: nil)
             |> push_event("flow_chat:reload_definition", %{definition: flow.definition})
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
  def handle_event("fix_with_ai", _params, %{assigns: %{selected_execution: %{}}} = socket) do
    %{selected_execution: execution, current_scope: scope} = socket.assigns

    cond do
      socket.assigns.pending_proposal ->
        {:noreply, Debug.open_review(socket)}

      socket.assigns.chat_loading ->
        {:noreply, assign(socket, chat_open: true)}

      true ->
        # The proposal shows on the canvas of the flow, not on the one of the execution
        socket =
          socket
          |> assign(show_executions_drawer: false)
          |> push_patch(to: EditHelpers.edit_path(socket))

        execution
        |> FlowAgent.fix(scope)
        |> agent_started(socket, FlowAgent.fix_message(execution))
    end
  end

  def handle_event("fix_with_ai", _params, socket), do: {:noreply, socket}

  @impl true
  def handle_event("new_chat", _params, socket) do
    flow = socket.assigns.flow

    _ = AgentConversations.archive_active_conversation(flow_subject(flow))

    {:noreply,
     assign(socket,
       chat_messages: [],
       chat_input: "",
       chat_loading: false,
       current_run_id: nil,
       current_stream: nil,
       current_stream_mode: nil
     )}
  end

  @impl true
  def handle_event("cancel_chat", _params, socket) do
    case AgentChat.cancel_run(socket.assigns.current_run_id) do
      {:ok, _run} ->
        {:noreply,
         socket
         |> assign_cancelled_chat()
         |> put_flash(:info, "Agent run canceled.")}

      {:error, :terminal_run} ->
        {:noreply,
         socket
         |> assign_finished_chat()
         |> put_flash(:info, "Agent run already finished.")}

      {:error, reason} ->
        require Logger
        Logger.warning("AgentConversations.cancel_run failed: #{inspect(reason)}")
        {:noreply, put_flash(socket, :error, "Could not cancel the agent run.")}
    end
  end

  # ── Node selection ───────────────────────────────────────────────────────

  @impl true
  def handle_event(
        "node_selected",
        %{"id" => id, "type" => type, "data" => data} = params,
        socket
      ) do
    # Normalize Drawflow class back to canonical type
    type = if type == "df-exec-data-node", do: "exec_data", else: type

    node_meta =
      Map.get(EditHelpers.node_type_map(), type, %{
        label: type,
        icon: "hero-cube",
        color: "#6b7280"
      })

    sub_flow_schema =
      if type == "sub_flow" do
        extract_payload_schema(data["flow_id"], socket)
      else
        socket.assigns.sub_flow_schema
      end

    definition = params["definition"] || socket.assigns.flow.definition

    {:noreply,
     socket
     |> assign(
       selected_node: %{
         id: id,
         type: type,
         data: data,
         label: node_meta[:label] || type,
         icon: node_meta[:icon] || "hero-cube",
         color: node_meta[:color] || "#6b7280",
         entries: EditHelpers.entries(definition, "n#{id}"),
         variables: EditHelpers.state_variables(definition)
       },
       sub_flow_schema: sub_flow_schema,
       properties_tab: "settings",
       show_run_drawer: false,
       show_automation_drawer: false,
       webhook_secret: nil
     )
     |> load_choices(type)
     |> Debug.follow_step()}
  end

  @impl true
  def handle_event("node_deselected", _params, socket) do
    {:noreply, assign(socket, selected_node: nil)}
  end

  @impl true
  def handle_event("update_node_data", params, socket) do
    with {field, value} <- extract_node_data_update(params),
         %{selected_node: node} when not is_nil(node) <- socket.assigns do
      updated_data = EditHelpers.apply_field_update(node.data, field, value)
      updated_node = %{node | data: updated_data}

      {:noreply,
       socket
       |> assign(selected_node: updated_node)
       |> push_event("set_node_data", %{id: node.id, data: updated_data})}
    else
      _ -> {:noreply, socket}
    end
  end

  @impl true
  def handle_event(
        "update_node_duration",
        %{"field" => field, "amount" => amount, "unit" => unit},
        socket
      )
      when field in ~w(timeout_ms duration_ms),
      do: change_field(socket, field, fn _before -> EditHelpers.duration(amount, unit) end)

  @impl true
  def handle_event("close_drawer", _params, socket) do
    {:noreply, leave_step(socket)}
  end

  @impl true
  def handle_event("toggle_drawer_expand", _params, socket) do
    {:noreply, assign(socket, drawer_expanded: !socket.assigns.drawer_expanded)}
  end

  # ── Properties tab ──────────────────────────────────────────────────────

  @impl true
  def handle_event("set_properties_tab", %{"tab" => tab}, socket) do
    {:noreply, assign(socket, properties_tab: tab)}
  end

  # ── Sub-flow picker ─────────────────────────────────────────────────────

  @impl true
  def handle_event("select_sub_flow", %{"flow_id" => flow_id}, socket) do
    node = socket.assigns.selected_node

    case node do
      nil ->
        {:noreply, socket}

      _ ->
        schema = extract_payload_schema(flow_id, socket)
        updated_data = Map.put(node.data, "flow_id", flow_id)

        existing_mapping = Map.get(node.data, "input_mapping", %{})

        input_mapping =
          Enum.reduce(schema, existing_mapping, fn field, acc ->
            Map.put_new(acc, field["name"], "")
          end)

        updated_data = Map.put(updated_data, "input_mapping", input_mapping)
        updated_node = %{node | data: updated_data}

        {:noreply,
         socket
         |> assign(selected_node: updated_node, sub_flow_schema: schema)
         |> push_event("set_node_data", %{id: node.id, data: updated_data})}
    end
  end

  @impl true
  def handle_event(
        "update_input_mapping",
        %{"field" => field, "value" => value},
        socket
      ) do
    change_field(socket, "input_mapping", &Map.put(&1 || %{}, field, value))
  end

  # ── Tools of the AI node ─────────────────────────────────────────────────

  @impl true
  def handle_event("toggle_tool", %{"type" => type, "id" => id}, socket),
    do: change_field(socket, "tools", &EditHelpers.toggle_tool(&1, type, id))

  @impl true
  def handle_event("toggle_tool_approval", %{"type" => type, "id" => id}, socket),
    do: change_field(socket, "tools", &EditHelpers.toggle_tool_approval(&1, type, id))

  @impl true
  def handle_event("toggle_tool_action", %{"id" => id, "value" => action}, socket),
    do: change_field(socket, "tools", &EditHelpers.toggle_tool_action(&1, id, action))

  # ── Form that an HTTP node sends ─────────────────────────────────────────

  @impl true
  def handle_event("add_body_part", _params, socket),
    do: change_field(socket, "body_parts", &((&1 || []) ++ [%{"name" => "", "value" => ""}]))

  @impl true
  def handle_event("remove_body_part", %{"index" => index}, socket),
    do: change_field(socket, "body_parts", &List.delete_at(&1 || [], String.to_integer(index)))

  @impl true
  def handle_event("change_body_part", %{"rows" => parts}, socket) do
    change_field(socket, "body_parts", fn before ->
      for {part, index} <- Enum.with_index(before || []),
          do: Map.merge(part, Map.take(parts["#{index}"] || %{}, ["name", "value"]))
    end)
  end

  @impl true
  def handle_event("add_header", _params, socket),
    do: change_field(socket, "headers", &Map.put_new(&1 || %{}, "", ""))

  @impl true
  def handle_event("remove_header", %{"index" => index}, socket) do
    change_field(socket, "headers", fn headers ->
      headers |> Enum.sort() |> List.delete_at(String.to_integer(index)) |> Map.new()
    end)
  end

  @impl true
  def handle_event("change_header", %{"rows" => rows}, socket) do
    headers = Map.new(rows, fn {_index, row} -> {String.trim(row["name"]), row["value"]} end)
    change_field(socket, "headers", fn _before -> headers end)
  end

  # ── Table node ───────────────────────────────────────────────────────────

  @impl true
  def handle_event("table_filters", %{"filters" => params}, socket),
    do: change_filters(socket, &FilterRows.from_params(params, &2, &1))

  @impl true
  def handle_event("add_table_filter", _params, socket),
    do: change_filters(socket, &(&1 ++ [FilterRows.new_filter(&2, &1)]))

  @impl true
  def handle_event("remove_table_filter", %{"index" => index}, socket),
    do:
      change_filters(socket, fn filters, _columns ->
        List.delete_at(filters, String.to_integer(index))
      end)

  @impl true
  def handle_event("table_values", %{"values" => values}, socket) do
    change_field(socket, "values", fn _before ->
      Map.reject(values, fn {_column, value} -> String.trim(value) == "" end)
    end)
  end

  # ── Schema builder events ───────────────────────────────────────────────

  @impl true
  def handle_event("schema_add_field", %{"schema-id" => schema_id, "path" => path}, socket) do
    new_field = %{"name" => "", "type" => "string", "required" => false, "constraints" => %{}}
    update_schema_at_path(socket, schema_id, path, fn fields -> fields ++ [new_field] end)
  end

  @impl true
  def handle_event("schema_remove_field", %{"schema-id" => schema_id, "path" => path}, socket) do
    {parent_path, index} = EditHelpers.split_path(path)

    update_schema_at_path(socket, schema_id, parent_path, fn fields ->
      List.delete_at(fields, index)
    end)
  end

  @impl true
  def handle_event(
        "schema_update_field",
        %{"schema-id" => schema_id, "path" => path, "prop" => prop, "value" => value},
        socket
      ) do
    {parent_path, index} = EditHelpers.split_path(path)

    update_schema_at_path(socket, schema_id, parent_path, fn fields ->
      List.update_at(fields, index, &EditHelpers.update_field_prop(&1, prop, value))
    end)
  end

  @impl true
  def handle_event(
        "schema_update_constraint",
        %{"schema-id" => schema_id, "path" => path, "prop" => prop, "value" => value},
        socket
      ) do
    {parent_path, index} = EditHelpers.split_path(path)

    update_schema_at_path(socket, schema_id, parent_path, fn fields ->
      List.update_at(fields, index, &EditHelpers.update_field_constraint(&1, prop, value))
    end)
  end

  @impl true
  def handle_event(
        "schema_update_mapping",
        %{"response-field" => response_field, "value" => state_var},
        socket
      ) do
    case socket.assigns.selected_node do
      nil ->
        {:noreply, socket}

      node ->
        mapping =
          EditHelpers.upsert_mapping(
            node.data["response_mapping"] || [],
            response_field,
            state_var
          )

        updated_data = Map.put(node.data, "response_mapping", mapping)
        updated_node = %{node | data: updated_data}

        {:noreply,
         socket
         |> assign(selected_node: updated_node)
         |> push_event("set_node_data", %{id: node.id, data: updated_data})}
    end
  end

  # ── JSON preview ─────────────────────────────────────────────────────────

  @impl true
  def handle_event("request_json_preview", _params, socket) do
    {:noreply, push_event(socket, "export_json_preview", %{})}
  end

  @impl true
  def handle_event("show_json_preview", %{"definition" => definition}, socket) do
    definition = EditHelpers.merge_node_data(definition, socket.assigns.selected_node)
    formatted = Jason.encode!(definition, pretty: true)
    {:noreply, assign(socket, show_json_modal: true, json_preview: formatted)}
  end

  @impl true
  def handle_event("close_json_modal", _params, socket) do
    {:noreply, assign(socket, show_json_modal: false)}
  end

  # ── Test Run ─────────────────────────────────────────────────────────────

  @impl true
  def handle_event("open_run_drawer", _params, socket) do
    example = SampleInput.generate(socket.assigns.flow)
    run_input = if example == %{}, do: "{}", else: Jason.encode!(example, pretty: true)
    fields = Interfaces.file_fields(socket.assigns.flow)

    {:noreply,
     socket
     |> back_to_flow()
     |> close_panels()
     |> FileUploads.clear_fields(socket.assigns.run_fields)
     |> FileUploads.allow_fields(fields, socket.assigns.flow.project_id)
     |> assign(
       run_fields: fields,
       show_run_drawer: true,
       run_error: nil,
       run_input: run_input
     )}
  end

  @impl true
  def handle_event("close_run_drawer", _params, socket) do
    {:noreply, assign(socket, show_run_drawer: false)}
  end

  @impl true
  def handle_event("update_run_input", %{"value" => value}, socket) do
    {:noreply, assign(socket, run_input: value)}
  end

  @impl true
  def handle_event("choose_file", _params, socket),
    do: {:noreply, assign(socket, run_error: nil)}

  @impl true
  def handle_event("cancel_file", params, socket),
    do: {:noreply, FileUploads.cancel(socket, params)}

  @impl true
  def handle_event("execute_test_run", _params, socket) do
    flow = socket.assigns.flow

    case Jason.decode(socket.assigns.run_input) do
      {:ok, input} when is_map(input) ->
        case RunFiles.add(socket, input) do
          {:ok, input} ->
            socket = FileUploads.clear_fields(socket, socket.assigns.run_fields)
            {:noreply, Debug.execute(socket, fn -> FlowExecutor.execute_sync(flow, input) end)}

          {:error, error} ->
            {:noreply, assign(socket, run_error: error)}
        end

      {:ok, _} ->
        {:noreply, assign(socket, run_error: "Input must be a JSON object")}

      {:error, _} ->
        {:noreply, assign(socket, run_error: "Invalid JSON")}
    end
  end

  # ── Activation ──────────────────────────────────────────────────────────

  @impl true
  def handle_event("activate_flow", _params, socket) do
    scope = socket.assigns.current_scope
    org = scope.organization
    flow = socket.assigns.flow

    with :ok <- Policy.authorize_and_track(:flow_update, scope, org) do
      flow = Flows.get_flow(org.id, flow.id)

      case Flows.activate_flow(flow) do
        {:ok, updated_flow} ->
          {:noreply,
           socket
           |> assign(flow: updated_flow)
           |> put_flash(:info, "Flow activated.")}

        {:error, reason} when is_binary(reason) ->
          {:noreply,
           put_flash(
             socket,
             :error,
             "Cannot activate: #{reason}"
           )}

        {:error, _changeset} ->
          {:noreply, put_flash(socket, :error, "Could not activate flow.")}
      end
    else
      {:error, _} -> {:noreply, put_flash(socket, :error, not_authorized())}
    end
  end

  @impl true
  def handle_event("deactivate_flow", _params, socket) do
    scope = socket.assigns.current_scope
    org = scope.organization
    flow = socket.assigns.flow

    with :ok <- Policy.authorize_and_track(:flow_update, scope, org) do
      case Flows.deactivate_flow(flow) do
        {:ok, updated_flow} ->
          {:noreply,
           socket
           |> assign(flow: updated_flow)
           |> put_flash(:info, "Flow deactivated.")}

        {:error, _} ->
          {:noreply, put_flash(socket, :error, "Could not deactivate flow.")}
      end
    else
      {:error, _} -> {:noreply, put_flash(socket, :error, not_authorized())}
    end
  end

  # ── Automation drawer ────────────────────────────────────────────────────

  @impl true
  def handle_event("open_automation_drawer", _params, socket) do
    {:noreply,
     socket
     |> back_to_flow()
     |> close_panels()
     |> assign(
       show_automation_drawer: true,
       schedules: FlowSchedules.list_for_flow(socket.assigns.flow.id),
       interfaces: interfaces(socket.assigns.flow)
     )}
  end

  @impl true
  def handle_event("close_automation_drawer", _params, socket),
    do: {:noreply, assign(socket, show_automation_drawer: false, webhook_secret: nil)}

  @impl true
  def handle_event("show_webhook_secret", _params, socket),
    do: {:noreply, assign(socket, webhook_secret: socket.assigns.flow.webhook_secret)}

  @impl true
  def handle_event("save_webhook_secret", %{"secret" => secret}, socket),
    do: {:noreply, put_webhook_secret(socket, &Flows.set_webhook_secret(&1, secret))}

  @impl true
  def handle_event("new_webhook_secret", _params, socket),
    do: {:noreply, put_webhook_secret(socket, &Flows.new_webhook_secret/1)}

  @impl true
  def handle_event("create_interface", %{"kind" => kind}, socket) when kind in ~w(form chat) do
    {:ok, interface} = Interfaces.create(socket.assigns.flow, kind)
    path = "#{socket.assigns.project_path}/#{kind}s/#{interface.id}"
    {:noreply, push_navigate(socket, to: path)}
  end

  @impl true
  def handle_event("set_error_flow", %{"error_flow_id" => id}, socket) do
    case Flows.set_error_flow(socket.assigns.flow, if(id != "", do: id)) do
      {:ok, flow} -> {:noreply, assign(socket, flow: flow)}
      {:error, _reason} -> {:noreply, put_flash(socket, :error, "Flow not found.")}
    end
  end

  # ── Executions Drawer ────────────────────────────────────────────────────

  @impl true
  def handle_event("open_executions_drawer", _params, socket) do
    {:noreply, push_patch(socket, to: history_path(EditHelpers.edit_path(socket)))}
  end

  @impl true
  def handle_event("toggle_executions_drawer_expand", _params, socket) do
    {:noreply,
     assign(socket, executions_drawer_expanded: !socket.assigns.executions_drawer_expanded)}
  end

  @impl true
  def handle_event("close_executions_drawer", _params, socket) do
    {:noreply,
     socket
     |> assign(show_executions_drawer: false, executions_drawer_expanded: false)
     |> push_patch(to: EditHelpers.edit_path(socket))}
  end

  @impl true
  def handle_event("select_execution", %{"id" => id}, socket) do
    {:noreply, push_patch(socket, to: EditHelpers.edit_path(socket, id))}
  end

  @impl true
  # Back to the same place of the history
  def handle_event("deselect_execution", _params, socket) do
    %{filter: filter, page: page} = socket.assigns.history || %{filter: "all", page: 1}
    path = history_path(EditHelpers.edit_path(socket), filter, page)
    {:noreply, push_patch(socket, to: path)}
  end

  @impl true
  def handle_event("toggle_exec_node", %{"node-id" => node_id}, socket) do
    expanded =
      if socket.assigns.expanded_exec_node == node_id, do: nil, else: node_id

    {:noreply, assign(socket, expanded_exec_node: expanded)}
  end

  @impl true
  def handle_event("open_exec_node", %{"node-id" => node_id}, socket),
    do: {:noreply, assign(socket, expanded_exec_node: node_id, selected_node: nil)}

  # ── Private helpers ─────────────────────────────────────────────────────

  defp persist_flow_definition(socket, definition) do
    flow = socket.assigns.flow
    scope = socket.assigns.current_scope
    org = scope.organization

    with :ok <- BlackboexFlow.validate(definition),
         :ok <- Policy.authorize_and_track(:flow_update, scope, org) do
      case Flows.update_definition(flow, definition, %{user_id: scope.user.id}) do
        {:ok, updated_flow} ->
          socket
          |> clear_flash(:error)
          |> assign(flow: updated_flow, save_status: :saved)
          |> push_event("definition_saved", %{})
          |> continue_after_save()

        {:error, _changeset} ->
          {:noreply,
           socket
           |> not_saved()
           |> put_flash(:error, "Could not save flow.")}
      end
    else
      {:error, reason} when is_binary(reason) ->
        {:noreply,
         socket
         |> not_saved()
         |> put_flash(:error, EditHelpers.not_saved_text(reason, definition))}

      {:error, _} ->
        {:noreply, socket |> not_saved() |> put_flash(:error, not_authorized())}
    end
  end

  defp not_saved(socket), do: assign(socket, save_status: :unsaved, after_save: nil)

  defp continue_after_save(%{assigns: %{after_save: {event, params}}} = socket),
    do: handle_event(event, params, assign(socket, after_save: nil))

  defp continue_after_save(socket), do: {:noreply, socket}

  defp applied(0), do: "Proposal applied."
  defp applied(1), do: "Proposal applied. Its example is now a test in Quality."
  defp applied(tests), do: "Proposal applied. Its #{tests} examples are now tests in Quality."

  defp update_pending_flow_proposal(socket, definition) do
    scope = socket.assigns.current_scope
    proposal_id = socket.assigns.pending_proposal.proposal_id

    with :ok <- BlackboexFlow.validate(definition),
         {:ok, proposal} <-
           ArtifactProposals.update_proposal_payload(
             scope.organization.id,
             proposal_id,
             %{"definition" => definition},
             %{user_id: scope.user.id}
           ) do
      {:noreply,
       socket
       |> assign(
         flow: %{socket.assigns.flow | definition: definition},
         save_status: :saved,
         pending_proposal: AgentChat.review(proposal)
       )
       |> refresh_review()
       |> push_event("definition_saved", %{})}
    else
      {:error, reason} when is_binary(reason) ->
        {:noreply,
         socket
         |> not_saved()
         |> put_flash(:error, EditHelpers.not_saved_text(reason, definition))}

      {:error, _reason} ->
        {:noreply,
         socket
         |> not_saved()
         |> put_flash(:error, "Could not save proposal.")}
    end
  end

  defp extract_node_data_update(%{"field" => field} = params) when is_binary(field) do
    {:ok, {field, Map.get(params, "value") || Map.get(params, field)}}
    |> case do
      {:ok, {_field, nil}} -> :error
      {:ok, pair} -> pair
    end
  end

  defp extract_node_data_update(%{"_target" => [field]} = params) when is_binary(field) do
    case Map.fetch(params, field) do
      {:ok, value} -> {field, value}
      :error -> :error
    end
  end

  defp extract_node_data_update(params) when is_map(params) do
    params
    |> Enum.reject(fn {key, _value} -> String.starts_with?(key, "_") end)
    |> case do
      [{field, value} | _] when is_binary(field) -> {field, value}
      _ -> :error
    end
  end

  defp node_execution_to_map(ne) do
    %{
      id: ne.node_id,
      status: ne.status,
      duration_ms: ne.duration_ms,
      output: ne.output,
      error: ne.error
    }
  end

  # The person fixed the flow because of an execution: the next step is to run it again
  defp offer_run_again(socket, nil), do: socket

  defp offer_run_again(socket, %{failed: failed}),
    do: push_patch(socket, to: EditHelpers.edit_path(socket, failed.id))

  defp refresh_review(%{assigns: %{review: nil}} = socket), do: socket
  defp refresh_review(socket), do: Debug.open_review(socket)

  defp node_names(definition) do
    definition
    |> Map.get("nodes", [])
    |> Map.new(fn n -> {n["id"], EditHelpers.step_name(n)} end)
  end

  defp extract_payload_schema("", _socket), do: []
  defp extract_payload_schema(nil, _socket), do: []

  defp extract_payload_schema(flow_id, socket) do
    project = socket.assigns.current_scope.project

    case Flows.get_project_flow(project.id, flow_id) do
      nil ->
        []

      flow ->
        (flow.definition || %{})
        |> Map.get("nodes", [])
        |> Enum.find(fn n -> n["type"] == "start" end)
        |> case do
          nil -> []
          start_node -> get_in(start_node, ["data", "payload_schema"]) || []
        end
    end
  end

  # Changes one field of the selected node, here and on the canvas
  defp change_field(%{assigns: %{selected_node: nil}} = socket, _field, _fun),
    do: {:noreply, socket}

  defp change_field(%{assigns: %{selected_node: %{data: data}}} = socket, field, fun),
    do: change_data(socket, Map.put(data, field, fun.(data[field])))

  defp change_data(%{assigns: %{selected_node: node}} = socket, data) do
    node = %{node | data: data}

    {:noreply,
     socket
     |> assign(selected_node: node)
     |> push_event("set_node_data", %{id: node.id, data: node.data})}
  end

  defp change_filters(%{assigns: %{selected_node: node, tables: tables}} = socket, fun) do
    case node && Enum.find(tables, &(&1.id == node.data["table_id"])) do
      nil ->
        {:noreply, socket}

      table ->
        columns = TableProperties.filter_columns(table)
        change_field(socket, "filters", &fun.(&1 || [], columns))
    end
  end

  # Read when the node opens: somebody can create a table in another tab
  defp load_choices(socket, "table"),
    do: assign(socket, tables: Tables.list(socket.assigns.flow.project_id))

  defp load_choices(socket, "knowledge"),
    do: assign(socket, collections: Knowledge.list(socket.assigns.flow.project_id))

  defp load_choices(socket, "ai"),
    do: assign(socket, tools: available_tools(socket.assigns.flow, socket.assigns.org_flows))

  defp load_choices(socket, _type), do: socket

  defp interfaces(flow),
    do: Map.new(~w(form chat), &{&1, Interfaces.for_flow(flow.id, &1)})

  # What an AI node of this flow can use: the data, the other flows and the APIs that can run
  defp available_tools(flow, flows) do
    apis =
      for api <- Apis.list_for_project(flow.project_id),
          api.status in ~w(compiled published),
          do: %{type: "api", id: api.id, name: api.name, description: api.description}

    tables =
      for table <- Tables.list(flow.project_id),
          do: %{type: "table", id: table.id, name: table.name, description: table.description}

    collections =
      for collection <- Knowledge.list(flow.project_id),
          do: %{
            type: "knowledge",
            id: collection.id,
            name: collection.name,
            description: collection.description
          }

    tables ++ collections ++ apis ++ Enum.map(flows, &Map.put(&1, :type, "flow"))
  end

  defp update_schema_at_path(
         %{assigns: %{selected_node: %{data: data}}} = socket,
         "response_schema",
         path,
         update_fn
       ) do
    before = data["response_schema"] || []
    fields = EditHelpers.apply_at_path(before, path, update_fn)
    mapping = EditHelpers.follow_fields(data["response_mapping"], before, fields)

    change_data(
      socket,
      Map.merge(data, %{"response_schema" => fields, "response_mapping" => mapping})
    )
  end

  defp update_schema_at_path(socket, schema_id, path, update_fn),
    do: change_field(socket, schema_id, &EditHelpers.apply_at_path(&1 || [], path, update_fn))

  # ── Flow Agent broadcasts ──────────────────────────────────────────────

  @impl true
  def handle_info({:agent_run_started, %{run_id: run_id}}, socket) do
    {:noreply,
     assign(socket,
       chat_loading: true,
       chat_messages:
         AgentChat.started(socket.assigns.chat_messages, :flow, socket.assigns.flow.id),
       current_run_id: run_id,
       current_stream: "",
       current_stream_mode: nil,
       chat_doing: nil,
       chat_open: true
     )}
  end

  @impl true
  def handle_info({:agent_stream_reset, %{run_id: run_id, doing: doing}}, socket) do
    if AgentChat.current_run?(socket, run_id),
      do: {:noreply, assign(socket, current_stream: "", chat_doing: doing)},
      else: {:noreply, socket}
  end

  @impl true
  def handle_info({:agent_delta, %{kind: :definition, delta: delta, run_id: run_id}}, socket) do
    if AgentChat.current_run?(socket, run_id) do
      next = (socket.assigns.current_stream || "") <> delta

      {:noreply,
       assign(socket,
         current_stream: next,
         current_stream_mode: :edit
       )}
    else
      {:noreply, socket}
    end
  end

  @impl true
  def handle_info({:agent_delta, %{kind: :explain, delta: delta, run_id: run_id}}, socket) do
    if AgentChat.current_run?(socket, run_id) do
      next = (socket.assigns.current_stream || "") <> delta

      {:noreply,
       assign(socket,
         current_stream: next,
         current_stream_mode: :explain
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
      {:noreply,
       assign(socket,
         chat_loading: false,
         current_stream: nil,
         current_run_id: nil,
         pending_plan: PlanReview.pending(:flow, socket.assigns.flow.id)
       )}
    else
      {:noreply, socket}
    end
  end

  @impl true
  def handle_info(
        {:agent_run_completed, %{run_id: run_id, result: %{kind: :explain, answer: answer}}},
        socket
      ) do
    if AgentChat.current_run?(socket, run_id) do
      assistant_msg = %{role: "assistant", content: answer, run_id: run_id}

      {:noreply,
       assign(socket,
         chat_loading: false,
         current_stream: nil,
         current_run_id: nil,
         chat_messages: cap_messages(socket.assigns.chat_messages ++ [assistant_msg])
       )}
    else
      {:noreply, socket}
    end
  end

  @impl true
  def handle_info(
        {:agent_run_completed,
         %{
           run_id: run_id,
           result: %{kind: :edit, definition: definition, summary: summary} = result
         }},
        socket
      )
      when is_map(definition) do
    if AgentChat.current_run?(socket, run_id) do
      flow = %{socket.assigns.flow | definition: definition}
      pending_proposal = AgentChat.completed_review(socket, result)
      assistant_msg = %{role: "assistant", content: summary, run_id: run_id}

      {:noreply,
       socket
       |> assign(
         flow: flow,
         chat_loading: false,
         current_stream: nil,
         current_run_id: nil,
         pending_proposal: pending_proposal,
         chat_messages: cap_messages(socket.assigns.chat_messages ++ [assistant_msg])
       )
       |> push_event("flow_chat:reload_definition", %{definition: definition})
       |> Debug.review_if_fix()}
    else
      {:noreply, socket}
    end
  end

  @impl true
  def handle_info({:agent_run_completed, _payload}, socket), do: {:noreply, socket}

  @impl true
  def handle_info({:agent_run_failed, %{run_id: run_id, reason: reason}}, socket) do
    if AgentChat.current_run?(socket, run_id) do
      system_msg = %{role: "system", content: "Agent failed: #{reason}"}

      {:noreply,
       socket
       |> assign(
         chat_loading: false,
         current_stream: nil,
         current_run_id: nil,
         chat_messages: cap_messages(socket.assigns.chat_messages ++ [system_msg])
       )
       |> put_flash(:error, "Agent failed: #{reason}")}
    else
      {:noreply, socket}
    end
  end

  # ── Async Task Results ─────────────────────────────────────────────────

  @impl true
  def handle_info({ref, result}, socket) when socket.assigns.run_task_ref == ref do
    Process.demonitor(ref, [:flush])

    case result do
      # One that failed also has something to show: the step, its data and how to fix it
      {_ok, %{execution_id: execution_id}} ->
        {:noreply,
         socket
         |> assign(running: false, run_task_ref: nil, show_run_drawer: false)
         |> push_patch(to: EditHelpers.edit_path(socket, execution_id))}

      {:error, reason} ->
        Logger.warning("Flow test run failed: #{inspect(reason)}")

        {:noreply,
         assign(socket,
           running: false,
           run_error: "Test run failed. Review the flow and try again.",
           run_task_ref: nil
         )}
    end
  end

  @impl true
  def handle_info({:DOWN, ref, :process, _pid, reason}, socket)
      when socket.assigns.run_task_ref == ref do
    Logger.warning("Flow test run task exited: #{inspect(reason)}")

    {:noreply,
     assign(socket,
       running: false,
       run_error: "Test run failed. Review the flow and try again.",
       run_task_ref: nil
     )}
  end

  # Catch-all: a stale/late task `{ref, _}` / `{:DOWN, ...}` whose ref no longer
  # matches (or any unrelated message) must not crash the LiveView.
  @impl true
  def handle_info(_msg, socket), do: {:noreply, socket}

  # ── Chat helpers ─────────────────────────────────────────────────────────

  defp dispatch_send_chat(socket, message) do
    opts = if socket.assigns.plan_first, do: [mode: :plan], else: []

    socket.assigns.flow
    |> FlowAgent.start(socket.assigns.current_scope, message, opts)
    |> agent_started(socket, message)
  end

  defp agent_started(result, socket, message) do
    case result do
      {:ok, _job} ->
        user_msg = %{role: "user", content: message, run_id: nil}

        {:noreply,
         socket
         |> assign(
           chat_loading: true,
           chat_input: "",
           chat_messages: cap_messages(socket.assigns.chat_messages ++ [user_msg]),
           chat_open: true
         )}

      {:error, :empty_message} ->
        {:noreply, socket}

      {:error, :message_too_long} ->
        {:noreply, put_flash(socket, :error, "Message is too long (max 10,000 characters).")}

      {:error, :definition_too_large} ->
        {:noreply,
         put_flash(
           socket,
           :error,
           "The current flow is too large for agent editing. Simplify it and try again."
         )}

      {:error, :agent_busy} ->
        {:noreply,
         put_flash(socket, :error, "A request is already in progress. Wait a few seconds.")}

      {:error, :unauthorized} ->
        {:noreply, put_flash(socket, :error, not_authorized())}

      {:error, reason} ->
        require Logger
        Logger.warning("FlowAgent.start failed: #{inspect(reason)}")
        {:noreply, put_flash(socket, :error, "Failed to start the agent. Try again.")}
    end
  end

  defp cap_messages(messages) when length(messages) > @chat_message_cap do
    Enum.take(messages, -@chat_message_cap)
  end

  defp cap_messages(messages), do: messages

  defp flow_with_pending_payload(flow, nil), do: flow

  defp flow_with_pending_payload(flow, proposal) do
    definition =
      get_in(proposal, [:payload, "definition"]) || get_in(proposal, ["payload", "definition"])

    if is_map(definition), do: %{flow | definition: definition}, else: flow
  end

  defp assign_cancelled_chat(socket) do
    canceled_msg = %{role: "system", content: AgentChat.canceled()}

    assign(socket,
      chat_loading: false,
      current_run_id: nil,
      current_stream: nil,
      current_stream_mode: nil,
      chat_messages: cap_messages(socket.assigns.chat_messages ++ [canceled_msg])
    )
  end

  defp put_webhook_secret(socket, change) do
    case change.(socket.assigns.flow) do
      {:ok, flow} ->
        socket
        |> assign(flow: flow, webhook_secret: flow.webhook_secret)
        |> put_flash(:info, "Secret saved. The one before does not work anymore.")

      {:error, _changeset} ->
        put_flash(socket, :error, "The secret needs from 16 to 500 characters.")
    end
  end

  defp assign_finished_chat(socket) do
    assign(socket,
      chat_loading: false,
      current_run_id: nil,
      current_stream: nil,
      current_stream_mode: nil
    )
  end

  # ── Render ───────────────────────────────────────────────────────────────

  @impl true
  def render(assigns) do
    ~H"""
    <div
      class="flex h-full flex-col overflow-hidden bg-background text-foreground"
      data-testid="flow-editor"
    >
      <.flow_header
        flow={@flow}
        scope={@current_scope}
        path={"#{@project_path}/flows/#{@flow.id}"}
        save_status={@save_status}
        chat_open={@chat_open}
      />

      <%!-- Editor area --%>
      <div class="flex flex-1 overflow-hidden">
        <.node_palette node_types={@node_types} />

        <%!-- Drawflow canvas --%>
        <div class="flex min-w-0 flex-1 flex-col">
          <.artifact_review_bar proposal={@pending_proposal} label="Flow proposal ready">
            <:actions>
              <.button
                :if={!@review}
                variant="outline"
                size="compact"
                phx-click="open_review"
                data-testid="flow-open-review"
              >
                <.icon name="hero-arrows-right-left" class="mr-1.5 size-3" /> See changes
              </.button>
            </:actions>
          </.artifact_review_bar>

          <div class="relative min-h-0 flex-1">
            <div
              id="drawflow-canvas"
              phx-hook="DrawflowEditor"
              phx-update="ignore"
              data-testid="flow-canvas"
              data-definition={Jason.encode!(@flow.definition)}
              class="parent-drawflow h-full w-full relative"
            >
              <.canvas_toolbar />
            </div>
            <%!-- The canvas belongs to the hook, so CSS knows when it has no steps --%>
            <div
              class="pointer-events-none absolute inset-0 hidden items-center justify-center p-6 text-center [.parent-drawflow:has(.drawflow:empty)+&]:flex"
              data-testid="flow-canvas-empty"
            >
              <div class="max-w-sm space-y-2">
                <.icon name="hero-play" class="mx-auto size-8 text-accent-emerald" />
                <p class="font-semibold">Begin with Start</p>
                <p class="text-sm text-muted-foreground">
                  Choose it on the left. Each step that you choose after it is already connected to the one before.
                </p>
              </div>
            </div>
          </div>
        </div>

        <%!-- Properties drawer --%>
        <.properties_drawer
          node={@selected_node}
          tab={@properties_tab}
          expanded={@drawer_expanded}
          state_variables={(@selected_node && @selected_node.variables) || []}
          org_flows={@org_flows}
          sub_flow_schema={@sub_flow_schema}
          tools={@tools}
          tables={@tables}
          tables_path={"#{@project_path}/tables"}
          collections={@collections}
          knowledge_path={"#{@project_path}/knowledge"}
          integrations_url={if !@llm_configured?, do: @configure_url}
        />

        <.automation_drawer
          show={@show_automation_drawer}
          webhook_secret={@webhook_secret}
          flow={@flow}
          schedules={@schedules}
          interfaces={@interfaces}
          flows={@org_flows}
          project_path={@project_path}
        />

        <%!-- Executions drawer (right of canvas) --%>
        <.executions_drawer
          show={@show_executions_drawer}
          history={@history}
          history_days={@current_scope.project.history_days}
          flow_path={"#{@project_path}/flows/#{@flow.id}/edit"}
          flow={@flow}
          selected_execution={@shown_execution}
          expanded_exec_node={@expanded_exec_node}
          expanded={@executions_drawer_expanded}
          node_names={node_names(@execution_definition || @flow.definition)}
          project_path={@project_path}
          version={@execution_version}
          rerun={@rerun}
          running={@running}
          configure_url={if !@llm_configured?, do: @configure_url}
        />

        <.step_test_drawer
          test={@step_test}
          running={@debug_task != nil}
          project_path={@project_path}
        />

        <.versions_drawer
          versions={@versions}
          selected={@selected_version}
          expanded={@debug_expanded}
        />

        <.review_drawer
          review={@review}
          running={@debug_task != nil}
          expanded={@debug_expanded}
        />

        <%!-- Test Run drawer (right of canvas) --%>
        <.run_drawer
          show={@show_run_drawer}
          run_input={@run_input}
          running={@running}
          unsaved={@save_status == :unsaved}
          run_error={@run_error}
          fields={@run_fields}
          uploads={assigns[:uploads] || %{}}
        />

        <%!-- Flow Agent chat drawer (right of canvas) --%>
        <.flow_chat_drawer
          show={@chat_open}
          messages={@chat_messages}
          input={@chat_input}
          loading={@chat_loading}
          current_stream={@current_stream}
          current_stream_mode={@current_stream_mode}
          doing={@chat_doing}
          cancelable={not is_nil(@current_run_id)}
          plan={@pending_plan}
          plan_first={@plan_first}
          llm_configured?={@llm_configured?}
          configure_url={@configure_url}
        />
      </div>

      <.json_preview_modal :if={@show_json_modal} json_preview={@json_preview} />
      <.confirm_dialog
        :if={@confirm}
        title={@confirm.title}
        description={@confirm.description}
        variant={@confirm.variant}
        confirm_label={@confirm.confirm_label}
        on_confirm={JS.push(@confirm.event, value: @confirm.meta)}
      />
    </div>
    """
  end

  @impl BlackboexWeb.Hooks.ConfirmDialog
  def build_confirm("new_webhook_secret", _params) do
    %{
      title: "Create another secret?",
      description:
        "The systems that use the current one stop working until you give them the new one.",
      variant: :warning,
      confirm_label: "Create another",
      event: "new_webhook_secret",
      meta: %{}
    }
  end

  def build_confirm(_action, _params), do: nil
end
