defmodule BlackboexWeb.FlowLive.Debug do
  @moduledoc """
  The part of the flow editor that finds and repairs problems: running an execution again,
  testing one step, the versions and the review of what the AI proposes.

      on_mount BlackboexWeb.FlowLive.Debug

  The hooks of the router run first, so `AuthorizeEvents` already checked who sends the event.
  Events that are not here go on to `FlowLive.Edit`.
  """

  import Phoenix.Component, only: [assign: 2]
  import Phoenix.LiveView, only: [attach_hook: 4, push_event: 3, push_patch: 2, put_flash: 3]

  alias Blackboex.AgentConversations
  alias Blackboex.ArtifactProposals
  alias Blackboex.FlowAgent
  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutor
  alias Blackboex.Flows
  alias BlackboexWeb.FlowLive.EditHelpers
  alias Phoenix.LiveView.Socket

  require Logger

  @closed [rerun: nil, step_test: nil, versions: nil, selected_version: nil, review: nil]
  @editor_drawers [
    show_run_drawer: false,
    show_executions_drawer: false,
    show_automation_drawer: false
  ]
  @waits_for_someone ~w(approval webhook_wait)

  @spec on_mount(:default, map(), map(), Socket.t()) :: {:cont, Socket.t()}
  def on_mount(:default, _params, _session, socket) do
    {:cont,
     socket
     |> assign(@closed)
     |> assign(debug_task: nil, debug_expanded: false, open_step: nil)
     |> attach_hook(:debug_events, :handle_event, &handle_event/3)
     |> attach_hook(:debug_results, :handle_info, &handle_info/2)}
  end

  # ── What the editor calls ────────────────────────────────────

  @doc "Closes what belongs to another execution or to no execution."
  @spec close(Socket.t()) :: Socket.t()
  def close(%{assigns: %{review: %{}}} = socket),
    do: socket |> assign(@closed) |> push_event("highlight_changes", %{nodes: []})

  def close(socket), do: assign(socket, @closed)

  @doc "Shows the proposal that waits for a decision, with the test when it is a fix."
  @spec open_review(Socket.t()) :: Socket.t()
  def open_review(%{assigns: %{pending_proposal: %{proposal_id: id}}} = socket) do
    org_id = socket.assigns.current_scope.organization.id
    proposal = ArtifactProposals.get_proposal(org_id, id)
    saved = Flows.get_flow(org_id, socket.assigns.flow.id)
    definition = proposal.payload["definition"]
    fix = FlowAgent.review_fix(proposal)

    run = proposal.run_id && AgentConversations.get_run(proposal.run_id)

    review = %{
      fix: fix,
      explanation: run && run.run_summary,
      examples: proposal.payload["examples"] || [],
      changes: Flows.changes(saved.definition || %{}, definition),
      names: names(definition),
      steps: if(fix && fix.test, do: tested_steps(fix.test, definition), else: [])
    }

    # The chat already said what it did, and the canvas needs the room
    socket
    |> only_mine()
    |> assign(review: review, chat_open: false)
    |> push_event("highlight_changes", %{
      nodes:
        for(
          step <- review.changes.steps,
          step.change != :removed,
          do: Map.take(step, [:id, :change])
        )
    })
  end

  def open_review(socket), do: assign(socket, review: nil)

  @doc "Opens the review of a run that ended, when it fixes an execution."
  @spec review_if_fix(Socket.t()) :: Socket.t()
  def review_if_fix(socket) do
    reviewed = open_review(socket)
    if reviewed.assigns.review && reviewed.assigns.review.fix, do: reviewed, else: socket
  end

  @doc "The test follows the step that the person selects on the canvas."
  @spec follow_step(Socket.t()) :: Socket.t()
  def follow_step(%{assigns: %{open_step: source_id}} = socket) when is_binary(source_id),
    do: socket |> assign(open_step: nil) |> open_step_test(source_id)

  def follow_step(%{assigns: %{step_test: %{}}} = socket), do: open_step_test(socket, nil)
  def follow_step(socket), do: socket

  @doc "Whether a step can be tested alone."
  @spec testable?(String.t()) :: boolean()
  def testable?(type), do: type not in @waits_for_someone and type != "exec_data"

  @doc "Runs an execution without blocking the screen. The editor shows it when it ends."
  @spec execute(Socket.t(), (-> term())) :: Socket.t()
  def execute(socket, fun) do
    task = Task.Supervisor.async_nolink(Blackboex.TaskSupervisor, fun)
    assign(socket, running: true, run_error: nil, run_task_ref: task.ref)
  end

  # ── Run again ────────────────────────────────────────────────

  defp handle_event("plan_run_again", params, socket) do
    {:halt, assign(socket, rerun: plan(socket, params["node-id"]))}
  end

  defp handle_event("cancel_run_again", _params, socket),
    do: {:halt, assign(socket, rerun: nil)}

  defp handle_event("run_again", _params, %{assigns: %{rerun: %{from: from}}} = socket)
       when not socket.assigns.running do
    case FlowExecutor.run_again(socket.assigns.selected_execution, from) do
      {:ok, execution} ->
        {:halt, execute(socket, fn -> FlowExecutor.execute(execution.id) end)}

      {:error, reason} ->
        {:halt, put_flash(socket, :error, problem(reason))}
    end
  end

  defp handle_event("run_again", _params, socket), do: {:halt, socket}

  # ── Test one step ────────────────────────────────────────────

  # From an execution: the canvas goes back to the flow, and selects the step
  defp handle_event("test_step_of_execution", %{"node-id" => node_id}, socket) do
    source = socket.assigns.selected_execution

    {:halt,
     socket
     |> assign(open_step: source && source.id, show_executions_drawer: false)
     |> push_patch(to: EditHelpers.edit_path(socket))
     |> push_event("select_node", %{id: node_id})}
  end

  defp handle_event("open_step_test", _params, socket), do: {:halt, open_step_test(socket, nil)}

  defp handle_event("close_step_test", _params, socket),
    do: {:halt, assign(socket, step_test: nil)}

  defp handle_event("choose_step_data", %{"source_id" => id}, socket),
    do: {:halt, open_step_test(socket, id)}

  # The canvas answers with `test_step` and the definition as it is there
  defp handle_event("run_step_test", _params, socket),
    do: {:halt, push_event(socket, "export_step_test", %{})}

  defp handle_event("test_step", %{"definition" => definition}, socket),
    do: {:halt, test_step(socket, definition)}

  # ── Versions ─────────────────────────────────────────────────

  defp handle_event("open_versions", _params, socket),
    do: {:halt, socket |> only_mine() |> load_versions()}

  defp handle_event("close_versions", _params, socket), do: {:halt, close(socket)}

  defp handle_event("deselect_version", _params, socket),
    do: {:halt, assign(socket, selected_version: nil)}

  defp handle_event("select_version", %{"number" => number}, socket) do
    number = String.to_integer(number)
    {:halt, compare(socket, number, if(number > 1, do: number - 1))}
  end

  defp handle_event("compare_version", %{"base" => base}, socket) do
    base = if base != "", do: String.to_integer(base)
    {:halt, compare(socket, socket.assigns.selected_version.version.number, base)}
  end

  defp handle_event("restore_version", _params, %{assigns: %{pending_proposal: %{}}} = socket) do
    {:halt, put_flash(socket, :error, "Accept or reject the proposal of the AI first.")}
  end

  defp handle_event("restore_version", %{"number" => number}, socket) do
    %{flow: flow, current_scope: scope} = socket.assigns

    case Flows.restore_version(flow, String.to_integer(number), scope.user.id) do
      {:ok, flow} ->
        {:halt,
         socket
         |> assign(flow: flow, selected_version: nil)
         |> load_versions()
         |> push_event("flow_chat:reload_definition", %{definition: flow.definition})
         |> put_flash(:info, "The flow is as it was in version #{number}.")}

      {:error, %Ecto.Changeset{changes: changes} = changeset} ->
        text = EditHelpers.refused_text(changeset, changes[:definition] || %{})
        {:halt, put_flash(socket, :error, text)}

      {:error, :not_found} ->
        {:halt, put_flash(socket, :error, "Could not go back to that version.")}
    end
  end

  # ── Review of a proposal ─────────────────────────────────────

  defp handle_event("open_review", _params, socket), do: {:halt, open_review(socket)}
  defp handle_event("close_review", _params, socket), do: {:halt, close(socket)}

  defp handle_event(
         "test_fix",
         _params,
         %{assigns: %{review: %{fix: %{failed: failed}}}} = socket
       ) do
    definition = socket.assigns.pending_proposal.payload["definition"]
    {:halt, start_task(socket, :fix, fn -> FlowAgent.test_fix(failed, definition) end)}
  end

  defp handle_event(
         "allow_call",
         _params,
         %{assigns: %{review: %{fix: %{test: test, verdict: {:stopped, stop}}}}} = socket
       )
       when stop.allowable?,
       do:
         {:halt, start_task(socket, :fix, fn -> FlowExecutor.allow_call(test, stop.node_id) end)}

  defp handle_event(event, _params, socket) when event in ~w(test_fix allow_call),
    do: {:halt, socket}

  defp handle_event("toggle_debug_expand", _params, socket),
    do: {:halt, assign(socket, debug_expanded: not socket.assigns.debug_expanded)}

  # ── Other drawers take the place of these ────────────────────

  defp handle_event(event, _params, socket)
       when event in ~w(open_run_drawer open_automation_drawer),
       do: {:cont, close(socket)}

  defp handle_event(event, _params, socket) when event in ~w(close_drawer node_deselected),
    do: {:cont, assign(socket, step_test: nil)}

  defp handle_event(_event, _params, socket), do: {:cont, socket}

  # ── Results ──────────────────────────────────────────────────

  defp handle_info({ref, result}, %{assigns: %{debug_task: %{ref: ref, kind: kind}}} = socket) do
    Process.demonitor(ref, [:flush])
    {:halt, socket |> assign(debug_task: nil) |> task_ended(kind, result)}
  end

  defp handle_info(
         {:DOWN, ref, :process, _pid, reason},
         %{assigns: %{debug_task: %{ref: ref}}} = socket
       ) do
    Logger.warning("Flow test exited: #{inspect(reason)}")

    {:halt,
     socket |> assign(debug_task: nil) |> put_flash(:error, "The test stopped. Try again.")}
  end

  defp handle_info(_message, socket), do: {:cont, socket}

  defp task_ended(%{assigns: %{step_test: %{node_id: node_id} = test}} = socket, :step, result) do
    case result do
      {_ok, %{execution_id: id}} ->
        result = id |> FlowExecutions.get_execution() |> FlowExecutions.hide_secrets()
        # The person may have chosen another step meanwhile
        if result.target_node_id == node_id,
          do: assign(socket, step_test: %{test | result: result}),
          else: socket
    end
  end

  defp task_ended(socket, :step, _result), do: socket

  defp task_ended(socket, :fix, result) do
    socket =
      case result do
        {:error, reason} when is_atom(reason) -> put_flash(socket, :error, problem(reason))
        _tested -> socket
      end

    if socket.assigns.review, do: open_review(socket), else: socket
  end

  defp start_task(%{assigns: %{debug_task: nil}} = socket, kind, fun) do
    task = Task.Supervisor.async_nolink(Blackboex.TaskSupervisor, fun)
    assign(socket, debug_task: %{ref: task.ref, kind: kind})
  end

  defp start_task(socket, _kind, _fun), do: socket

  # ── The plan of a new run ────────────────────────────────────

  @spec plan(Socket.t(), String.t() | nil) :: map() | nil
  defp plan(%{assigns: %{selected_execution: nil}}, _from), do: nil

  defp plan(%{assigns: %{selected_execution: execution}}, from) do
    flow = Flows.get_flow(execution.organization_id, execution.flow_id)
    reused = FlowExecutor.reused_nodes(execution, from)

    # A condition that keeps its result also keeps the branch it took
    results = by_node(execution.node_executions)

    taken? = fn edge ->
      edge["source"] not in reused or
        results[edge["source"]].output["branch"] in [nil, edge["source_port"]]
    end

    steps =
      for node <- FlowExecutor.walk(flow.definition, taken?) do
        state =
          cond do
            node["id"] in reused -> :saved
            FlowExecutor.calls_outside?(node["type"], node["data"]) -> :calls
            true -> :runs
          end

        step(node, state)
      end

    %{from: from, name: from && names(flow.definition)[from], steps: steps}
  end

  # ── The test of a step ───────────────────────────────────────

  defp open_step_test(%{assigns: %{selected_node: nil}} = socket, _source_id), do: socket

  defp open_step_test(%{assigns: %{selected_node: node, flow: flow}} = socket, source_id) do
    if testable?(node.type) do
      node_id = "n#{node.id}"
      entries = FlowExecutor.entries(flow.definition, node_id)
      sources = FlowExecutions.list_executions_with_result(flow.id, entries.nodes)
      source = Enum.find(sources, &(&1.id == source_id)) || List.first(sources)

      socket
      |> only_mine()
      |> assign(
        step_test:
          Map.merge(received(source, node_id, flow.definition), %{
            node_id: node_id,
            type: node.type,
            name: node.data["name"] || node.label,
            calls_outside?: FlowExecutor.calls_outside?(node.type, node.data),
            sources: sources,
            source: source,
            result: nil,
            problem: nil
          })
      )
    else
      assign(socket, step_test: nil)
    end
  end

  defp received(nil, _node_id, _definition), do: %{input: nil, state: %{}, before: nil}

  defp received(source, node_id, definition) do
    source = source.id |> FlowExecutions.get_execution() |> FlowExecutions.hide_secrets()

    received =
      case FlowExecutor.received(source, node_id, definition) do
        {:ok, received} -> received
        {:error, :not_found} -> %{input: nil, state: %{}}
      end

    Map.put(received, :before, by_node(source.node_executions)[node_id])
  end

  defp test_step(%{assigns: %{step_test: %{source: %{} = source} = test}} = socket, definition) do
    definition = EditHelpers.merge_node_data(definition, socket.assigns.selected_node)

    case FlowExecutor.test_node(source, test.node_id, definition) do
      {:ok, execution} ->
        socket
        |> assign(step_test: %{test | problem: nil, result: nil})
        |> start_task(:step, fn -> FlowExecutor.execute(execution.id) end)

      {:error, reason} ->
        assign(socket, step_test: %{test | problem: problem(reason), result: nil})
    end
  end

  defp test_step(socket, _definition), do: socket

  # ── Versions ─────────────────────────────────────────────────

  defp load_versions(socket),
    do: assign(socket, versions: Flows.list_versions(socket.assigns.flow))

  defp compare(socket, number, base) do
    version = find_version(socket, number)

    if version do
      # In the order they happened: what the later one changed
      [before, later] =
        Enum.sort_by([find_version(socket, base), version], &((&1 && &1.number) || 0))

      changes = Flows.changes((before && before.definition) || %{}, later.definition)
      assign(socket, selected_version: %{version: version, base: base, changes: changes})
    else
      socket
    end
  end

  defp find_version(socket, number),
    do: Enum.find(socket.assigns.versions || [], &(&1.number == number))

  # ── The test of a fix ────────────────────────────────────────

  defp tested_steps(test, definition) do
    nodes = by_node(test.node_executions)

    for node <- FlowExecutor.walk(definition),
        ran = nodes[node["id"]],
        state = tested_state(ran, node["data"], test),
        do: step(node, state)
  end

  defp tested_state(%{reused: true}, _data, _test), do: :saved
  defp tested_state(%{status: "failed"}, _data, _test), do: :failed
  defp tested_state(%{status: "halted"}, _data, _test), do: :stopped

  defp tested_state(%{status: "completed"} = node, data, test) do
    outside? = FlowExecutor.calls_outside?(node.node_type, data)

    if outside? and node.node_id not in test.allowed_nodes,
      do: :answered,
      else: :worked
  end

  defp tested_state(_skipped, _data, _test), do: nil

  # ── Helpers ──────────────────────────────────────────────────

  defp only_mine(socket), do: socket |> close() |> assign(@editor_drawers)

  defp step(node, state) do
    %{id: node["id"], type: node["type"], name: EditHelpers.step_name(node), state: state}
  end

  defp names(definition),
    do: Map.new(FlowExecutor.walk(definition), &{&1["id"], step(&1, nil).name})

  defp by_node(node_executions), do: Map.new(node_executions, &{&1.node_id, &1})

  defp problem(:no_data), do: "The step before this one has no result in that execution."
  defp problem(:not_ended), do: "That execution did not end yet."
  defp problem(:not_waiting), do: "That call was already allowed."
  defp problem(:waits_for_someone), do: "This step waits for someone, so it has nothing to test."
  defp problem(:not_found), do: "The flow on the canvas is not complete. Check its connections."
  defp problem(_reason), do: "Something went wrong. Try again."
end
