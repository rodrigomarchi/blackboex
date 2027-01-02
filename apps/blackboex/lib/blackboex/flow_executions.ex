defmodule Blackboex.FlowExecutions do
  @moduledoc """
  The FlowExecutions context. Manages execution records for flows and their nodes.
  """

  import Ecto.Query, warn: false

  alias Blackboex.Files
  alias Blackboex.FlowExecutions.FlowExecution
  alias Blackboex.FlowExecutions.FlowExecutionQueries
  alias Blackboex.FlowExecutions.Lifecycle
  alias Blackboex.FlowExecutions.NodeExecution
  alias Blackboex.FlowExecutions.NodeStep
  alias Blackboex.FlowExecutions.NodeSteps
  alias Blackboex.FlowExecutor.EnvResolver
  alias Blackboex.Flows
  alias Blackboex.Flows.Flow
  alias Blackboex.ProjectEnvVars
  alias Blackboex.Repo

  @page_size 25

  @type summary :: %{
          id: Ecto.UUID.t(),
          node_id: String.t() | nil,
          status: String.t(),
          flow_id: Ecto.UUID.t(),
          flow_name: String.t()
        }

  # ── FlowExecution ─────────────────────────────────────────

  @doc "The value as a flow sees it, or why it cannot be saved."
  @spec check_json(term()) :: {:ok, term()} | {:error, String.t()}
  defdelegate check_json(value), to: Blackboex.FlowExecutions.Json, as: :normalize

  @doc """
  `origin` says which execution started it: `%{parent_execution_id: _, parent_node_id: _}` for a
  sub-flow, `%{failed_execution_id: _}` for an error flow, `%{schedule_id: _}` for a schedule,
  `%{interface_id: _}` for a form, and also `:conversation_id` for a chat. A webhook gives
  `%{shared_state: %{"request" => _}}`. The files of the input stay while the execution does.
  """
  @spec create_execution(Blackboex.Flows.Flow.t(), term(), map()) ::
          {:ok, FlowExecution.t()} | {:error, Ecto.Changeset.t()}
  def create_execution(flow, input \\ %{}, origin \\ %{}) do
    attrs = %{
      flow_id: flow.id,
      organization_id: flow.organization_id,
      project_id: flow.project_id,
      definition: flow.definition,
      input: Files.resolve(flow.project_id, input),
      status: "pending"
    }

    Repo.transact(fn ->
      with {:ok, execution} <-
             %FlowExecution{}
             |> FlowExecution.changeset(Map.merge(attrs, origin))
             |> Repo.insert(),
           :ok <- Files.use_in_execution(execution.id, execution.input),
           do: {:ok, execution}
    end)
  end

  # ── Lifecycle ─────────────────────────────────────────────

  defdelegate claim(id), to: Lifecycle
  defdelegate renew_lease(id), to: Lifecycle
  defdelegate load_plan(execution), to: Lifecycle
  defdelegate definition(id), to: Lifecycle
  defdelegate origin(execution), to: Lifecycle
  defdelegate halt(id, node_ids), to: Lifecycle
  defdelegate resume(id, match, payload), to: Lifecycle
  defdelegate answer_wait(id, fun), to: Lifecycle
  defdelegate finish(id, fun), to: Lifecycle
  defdelegate cancel(id, reason), to: Lifecycle
  defdelegate cancel_children(id, reason), to: Lifecycle
  defdelegate child(flow, input, parent_id, node_id), to: Lifecycle
  defdelegate waiting_children(id), to: Lifecycle
  defdelegate list_interrupted(), to: Lifecycle

  @spec get_execution(Ecto.UUID.t()) :: FlowExecution.t() | nil
  def get_execution(id) do
    id
    |> FlowExecutionQueries.by_id()
    |> FlowExecutionQueries.with_node_executions()
    |> Repo.one()
  end

  @doc """
  The executions around this one: `started_by`, of the flow that runs this one in a step or
  that failed, and `started`, those of the flows that its steps ran. `node_id` of these is the
  step, and for a tool of AI also the position, as in `n3:2`.
  """
  @spec related(FlowExecution.t()) :: %{started_by: summary() | nil, started: [summary()]}
  def related(%FlowExecution{} = execution) do
    started = execution.id |> FlowExecutionQueries.children() |> FlowExecutionQueries.summaries()
    before = execution.parent_execution_id || execution.failed_execution_id

    started_by =
      before && before |> FlowExecutionQueries.by_id() |> FlowExecutionQueries.summaries()

    %{started_by: started_by && Repo.one(started_by), started: Repo.all(started)}
  end

  @spec get_execution_for_org(Ecto.UUID.t(), Ecto.UUID.t()) :: FlowExecution.t() | nil
  def get_execution_for_org(org_id, id) do
    org_id
    |> FlowExecutionQueries.by_org_and_id(id)
    |> FlowExecutionQueries.with_node_executions()
    |> Repo.one()
  end

  @spec get_execution_for_flow(Ecto.UUID.t(), Ecto.UUID.t()) :: FlowExecution.t() | nil
  def get_execution_for_flow(flow_id, id) do
    flow_id
    |> FlowExecutionQueries.by_flow_and_id(id)
    |> FlowExecutionQueries.with_node_executions()
    |> Repo.one()
  end

  @doc "The address where another system sees an execution. Its id opens it, and nobody can guess it."
  @spec url(Flow.t(), Ecto.UUID.t()) :: String.t()
  def url(flow, id), do: Blackboex.public_url("#{Flows.webhook_path(flow)}/executions/#{id}")

  @doc "Where another system sends the event that the execution waits for."
  @spec resume_url(Flow.t(), Ecto.UUID.t(), String.t()) :: String.t()
  def resume_url(flow, id, event_type),
    do: "#{resume_url(flow, id)}/#{resume_segment(event_type)}"

  @doc "The same address, before the name of the event."
  @spec resume_url(Flow.t(), Ecto.UUID.t()) :: String.t()
  def resume_url(flow, id), do: url(flow, id) <> "/resume"

  @doc "The name of an event in an address."
  @spec resume_segment(String.t()) :: String.t()
  def resume_segment(event_type), do: URI.encode(event_type, &URI.char_unreserved?/1)

  @doc """
  The execution as a person, or an AI, can read it: the values of the env vars of the project are
  only their names, `{{env.NAME}}`. To run something, use the one that is not hidden.
  """
  @spec hide_secrets(FlowExecution.t()) :: FlowExecution.t()
  def hide_secrets(%FlowExecution{} = execution) do
    env = ProjectEnvVars.load_runtime_map(execution.project_id)
    hide(execution, [:input, :output, :error, :node_executions], env)
  end

  defp hide(record, fields, env) do
    Enum.reduce(fields, record, fn field, record ->
      Map.update!(record, field, &hide_field(&1, env))
    end)
  end

  defp hide_field([%NodeExecution{} | _] = nodes, env),
    do: Enum.map(nodes, &hide(&1, [:output, :error, :undo_error, :steps], env))

  defp hide_field([%NodeStep{} | _] = steps, env),
    do: Enum.map(steps, &hide(&1, [:text, :arguments, :result, :error], env))

  defp hide_field(%Ecto.Association.NotLoaded{} = missing, _env), do: missing
  defp hide_field(value, env), do: EnvResolver.redact(value, env)

  @doc "A page of the history of a flow, the last ones first. The filters are in `history_filters/0`."
  @spec list_executions_for_flow(Ecto.UUID.t(), String.t(), pos_integer()) :: [FlowExecution.t()]
  def list_executions_for_flow(flow_id, filter \\ "all", page \\ 1) do
    flow_id
    |> FlowExecutionQueries.list_for_flow()
    |> FlowExecutionQueries.filtered(filter)
    |> FlowExecutionQueries.page(page, @page_size)
    |> Repo.all()
  end

  @doc "The last runs of each flow, the oldest first: `%{id, flow_id, status, inserted_at}`."
  @spec last_runs([Blackboex.Flows.Flow.t()], pos_integer()) :: %{Ecto.UUID.t() => [map()]}
  def last_runs(flows, count) do
    flows
    |> Enum.map(& &1.id)
    |> FlowExecutionQueries.last_runs(count)
    |> Repo.all()
    |> Enum.group_by(& &1.flow_id)
  end

  @doc "The last runs of a project that failed since a time, with their flow."
  @spec recent_failures(Ecto.UUID.t(), DateTime.t(), pos_integer()) :: [FlowExecution.t()]
  def recent_failures(project_id, since, count),
    do: project_id |> FlowExecutionQueries.failures(since) |> limit(^count) |> Repo.all()

  @spec history_filters() :: [String.t()]
  def history_filters, do: ["all" | Map.keys(FlowExecutionQueries.filters())]

  @doc "How many executions a flow has in each filter of its history."
  @spec count_executions_for_flow(Ecto.UUID.t()) :: %{String.t() => non_neg_integer()}
  def count_executions_for_flow(flow_id) do
    counts = flow_id |> FlowExecutionQueries.count_by_status() |> Repo.all() |> Map.new()

    FlowExecutionQueries.filters()
    |> Map.new(fn {filter, statuses} ->
      {filter, statuses |> Enum.map(&Map.get(counts, &1, 0)) |> Enum.sum()}
    end)
    |> Map.put("all", counts |> Map.values() |> Enum.sum())
  end

  @doc "How many pages a history with `count` executions has."
  @spec pages(non_neg_integer()) :: pos_integer()
  def pages(count), do: max(ceil(count / @page_size), 1)

  @doc "The last 20 executions that can give a node its data: the ones where a node before it completed."
  @spec list_executions_with_result(Ecto.UUID.t(), [String.t()]) :: [FlowExecution.t()]
  def list_executions_with_result(flow_id, previous_ids),
    do: flow_id |> FlowExecutionQueries.with_result_of(previous_ids, 20) |> Repo.all()

  @doc "The last test of a definition as the fix of an execution."
  @spec last_fix_test(Ecto.UUID.t(), map()) :: FlowExecution.t() | nil
  def last_fix_test(source_id, definition) do
    source_id
    |> FlowExecutionQueries.fix_tests(definition)
    |> FlowExecutionQueries.with_node_executions()
    |> limit(1)
    |> Repo.one()
  end

  @doc "Lets a node of the test of a fix call the outside. It must be waiting for that."
  @spec allow_node(Ecto.UUID.t(), String.t()) :: {:ok, NodeExecution.t()} | {:error, :not_waiting}
  def allow_node(execution_id, node_id) do
    Lifecycle.answer_wait(execution_id, fn ->
      halted = [flow_execution_id: execution_id, node_id: node_id, status: "halted"]

      case Repo.get_by(NodeExecution, halted) do
        nil ->
          {:error, :not_waiting}

        node ->
          Repo.update_all(from(e in FlowExecution, where: e.id == ^execution_id),
            push: [allowed_nodes: node_id]
          )

          {:ok, node}
      end
    end)
  end

  @spec complete_execution(FlowExecution.t(), term(), integer()) ::
          {:ok, FlowExecution.t()} | {:error, Ecto.Changeset.t()}
  def complete_execution(%FlowExecution{} = execution, output, duration_ms) do
    execution
    |> FlowExecution.changeset(%{
      status: "completed",
      output: output,
      finished_at: DateTime.utc_now(),
      duration_ms: duration_ms
    })
    |> Repo.update()
  end

  @spec fail_execution(FlowExecution.t(), String.t()) ::
          {:ok, FlowExecution.t()} | {:error, Ecto.Changeset.t()}
  def fail_execution(%FlowExecution{} = execution, error) do
    execution
    |> FlowExecution.changeset(%{
      status: "failed",
      error: error,
      finished_at: DateTime.utc_now(),
      duration_ms: time_since(execution.started_at)
    })
    |> Repo.update()
  end

  defp time_since(nil), do: nil
  defp time_since(start), do: DateTime.diff(DateTime.utc_now(), start, :millisecond)

  @spec merge_shared_state(Ecto.UUID.t(), map()) :: :ok | {:error, any()}
  def merge_shared_state(execution_id, new_state) when is_map(new_state) do
    from(e in FlowExecution,
      where: e.id == ^execution_id,
      update: [
        set: [
          shared_state:
            fragment("COALESCE(shared_state, '{}'::jsonb) || ?::jsonb", type(^new_state, :map))
        ]
      ]
    )
    |> Repo.update_all([])

    :ok
  end

  @doc """
  What the searches in documents, the other flows and the tools of the AI gave in each execution:
  `%{id => [result]}`.
  """
  @spec found([Ecto.UUID.t()]) :: %{Ecto.UUID.t() => [term()]}
  def found(ids) do
    outputs = ids |> FlowExecutionQueries.outputs(~w(knowledge sub_flow)) |> Repo.all()
    results = ids |> FlowExecutionQueries.tool_results() |> Repo.all()
    Enum.group_by(outputs ++ results, &elem(&1, 0), &elem(&1, 1))
  end

  # ── NodeStep ──────────────────────────────────────────────

  defdelegate list_steps(node_execution_id), to: NodeSteps, as: :list
  defdelegate add_steps(node_execution_id, steps), to: NodeSteps, as: :add
  defdelegate update_step(step, attrs), to: NodeSteps, as: :update

  # ── NodeExecution ─────────────────────────────────────────

  @doc "Records that a node is running. A node that was interrupted starts again."
  @spec start_node_execution(Ecto.UUID.t(), String.t(), atom() | String.t()) :: NodeExecution.t()
  def start_node_execution(execution_id, node_id, node_type) do
    %NodeExecution{}
    |> NodeExecution.changeset(%{
      flow_execution_id: execution_id,
      node_id: node_id,
      node_type: to_string(node_type),
      status: "running",
      started_at: DateTime.utc_now()
    })
    |> Repo.insert!(
      on_conflict: {:replace, [:status, :started_at, :updated_at]},
      conflict_target: [:flow_execution_id, :node_id],
      returning: true
    )
  end

  @doc "Copies the results of some nodes from another execution."
  @spec reuse_nodes(Ecto.UUID.t(), Ecto.UUID.t(), [String.t()]) :: :ok
  def reuse_nodes(execution_id, source_id, node_ids) do
    fields = [
      :node_id,
      :node_type,
      :status,
      :output,
      :started_at,
      :finished_at,
      :duration_ms,
      :inserted_at
    ]

    rows =
      for node <-
            Repo.all(
              from n in NodeExecution,
                where: n.flow_execution_id == ^source_id and n.node_id in ^node_ids
            ) do
        node
        |> Map.take(fields)
        |> Map.merge(%{
          id: Ecto.UUID.generate(),
          flow_execution_id: execution_id,
          reused: true,
          updated_at: DateTime.utc_now()
        })
      end

    Repo.insert_all(NodeExecution, rows)
    Files.use_in_execution(execution_id, Enum.map(rows, & &1.output))
  end

  @doc "Records the nodes of a branch that was not taken."
  @spec skip_nodes(Ecto.UUID.t(), [{String.t(), atom()}]) :: :ok
  def skip_nodes(execution_id, nodes) do
    now = DateTime.utc_now()

    rows =
      for {node_id, type} <- nodes do
        %{
          id: Ecto.UUID.generate(),
          flow_execution_id: execution_id,
          node_id: node_id,
          node_type: Atom.to_string(type),
          status: "skipped",
          started_at: now,
          finished_at: now,
          duration_ms: 0,
          inserted_at: now,
          updated_at: now
        }
      end

    Repo.insert_all(NodeExecution, rows, on_conflict: :nothing)
    :ok
  end

  @doc "Records what a node waits for. `state` is kept for when it arrives."
  @spec halt_node_execution(NodeExecution.t(), map(), map()) ::
          {:ok, NodeExecution.t()} | {:error, Ecto.Changeset.t()}
  def halt_node_execution(%NodeExecution{} = node_exec, wait, state) do
    node_exec
    |> NodeExecution.changeset(%{
      status: "halted",
      wait_event_type: wait[:event_type],
      wait_until: wait_until(wait[:timeout_ms]),
      waits_on: wait[:waits_on] || [],
      output: %{"state" => state}
    })
    |> Repo.update()
  end

  defp wait_until(nil), do: nil
  defp wait_until(ms), do: DateTime.add(DateTime.utc_now(), ms, :millisecond)

  @spec complete_node_execution(NodeExecution.t(), map(), integer()) ::
          {:ok, NodeExecution.t()} | {:error, Ecto.Changeset.t()}
  def complete_node_execution(%NodeExecution{} = node_exec, output, duration_ms) do
    :ok = Files.use_in_execution(node_exec.flow_execution_id, output)

    node_exec
    |> NodeExecution.changeset(%{
      status: "completed",
      output: output,
      finished_at: DateTime.utc_now(),
      duration_ms: duration_ms
    })
    |> Repo.update()
  end

  @doc "Saves if the undo of a node worked, when the flow failed after it."
  @spec undo_node_execution(Ecto.UUID.t(), String.t(), :ok | {:error, String.t()}) :: :ok
  def undo_node_execution(execution_id, node_id, result) do
    error = with :ok <- result, do: nil
    error = with {:error, reason} <- error, do: reason

    NodeExecution
    |> Repo.get_by!(flow_execution_id: execution_id, node_id: node_id)
    |> NodeExecution.changeset(%{undone: error == nil, undo_error: error})
    |> Repo.update!()

    :ok
  end

  @spec fail_node_execution(NodeExecution.t(), String.t()) ::
          {:ok, NodeExecution.t()} | {:error, Ecto.Changeset.t()}
  def fail_node_execution(%NodeExecution{} = node_exec, error) do
    node_exec
    |> NodeExecution.changeset(%{
      status: "failed",
      error: error,
      finished_at: DateTime.utc_now(),
      duration_ms: time_since(node_exec.started_at)
    })
    |> Repo.update()
  end
end
