defmodule Blackboex.Quality.Runs do
  @moduledoc """
  Tries all the cases of a flow on one of its versions.

  Each case is an execution of its own, of the kind `case`, and one job of
  `Blackboex.Workers.QualityWorker`. A job that starts again after a deploy continues the same
  execution, so no case is lost and no answer is paid twice.
  """

  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutor
  alias Blackboex.Flows
  alias Blackboex.Flows.Flow
  alias Blackboex.Quality.Grader
  alias Blackboex.Quality.QualityQueries
  alias Blackboex.Quality.Result
  alias Blackboex.Quality.Run
  alias Blackboex.Repo
  alias Blackboex.Workers.QualityWorker

  @doc "Starts a run in the background. Only one at a time for each flow."
  @spec start(Flow.t(), pos_integer(), integer() | nil) ::
          {:ok, Run.t()} | {:error, :no_cases | :not_found | :running}
  def start(%Flow{} = flow, version, user_id) do
    cases = flow.id |> QualityQueries.cases() |> Repo.all()

    with :ok <- if(cases == [], do: {:error, :no_cases}, else: :ok),
         %{definition: definition} <- Flows.get_version(flow, version) || {:error, :not_found} do
      flow = %{flow | definition: definition}
      Repo.transact(fn -> create_alone(flow, version, cases, user_id) end)
    end
  end

  # Two people that start at the same time wait for each other here
  defp create_alone(flow, version, cases, user_id) do
    Repo.query!("SELECT 1 FROM flows WHERE id = $1 FOR UPDATE", [Ecto.UUID.dump!(flow.id)])

    if running?(flow),
      do: {:error, :running},
      else: {:ok, create(flow, version, cases, user_id)}
  end

  defp running?(flow),
    do: flow.id |> QualityQueries.runs() |> QualityQueries.running() |> Repo.exists?()

  defp create(flow, version, cases, user_id) do
    run =
      Repo.insert!(%Run{
        flow_id: flow.id,
        project_id: flow.project_id,
        version: version,
        total: length(cases),
        created_by_id: user_id
      })

    for test_case <- cases do
      {:ok, execution} = FlowExecutions.create_execution(flow, test_case.input, origin(test_case))

      result =
        Repo.insert!(%Result{
          run_id: run.id,
          case_id: test_case.id,
          execution_id: execution.id,
          checks: test_case.checks
        })

      {:ok, _job} = QualityWorker.enqueue(result.id)
    end

    run
  end

  defp origin(test_case) do
    state = if test_case.request, do: %{"request" => test_case.request}, else: %{}
    %{kind: "case", answers: test_case.answers, shared_state: state} |> in_chat(test_case.input)
  end

  # The AI of a chat gets other instructions, also in a test
  defp in_chat(origin, %{"conversation_id" => id}) do
    case Ecto.UUID.cast(id) do
      {:ok, id} -> Map.put(origin, :conversation_id, id)
      :error -> origin
    end
  end

  defp in_chat(origin, _input), do: origin

  # ── One case ─────────────────────────────────────────────────

  @doc "Runs a case and checks its answer. `:running` when another process has its execution."
  @spec run_case(Ecto.UUID.t()) :: :ok | :running
  def run_case(result_id) do
    case Result |> Repo.get(result_id) |> Repo.preload([:run, case: :flow]) do
      %Result{status: :waiting, execution_id: id} = result when id != nil ->
        with {:ok, attrs} <- try_case(result, FlowExecutor.execute(id)), do: finish(result, attrs)

      %Result{status: :waiting} = result ->
        finish(result, %{status: :error, error: "Its execution was deleted"})

      _done_or_deleted ->
        :ok
    end
  end

  defp try_case(_result, {:ok, %{running: true}}), do: :running

  defp try_case(result, {:ok, %{output: output, duration_ms: duration_ms}}) do
    execution = FlowExecutions.get_execution(result.execution_id)
    cost = cost(execution)
    flow = result.case.flow
    answer = %{input: execution.input, output: output, ran: ran(execution)}

    options = [
      organization_id: flow.organization_id,
      project_id: flow.project_id,
      flow_id: flow.id,
      user_id: result.run.created_by_id
    ]

    attrs = %{output: output, duration_ms: duration_ms}

    case Grader.grade(result.checks, answer, options) do
      {:ok, checks, grading} ->
        status = if Enum.all?(checks, & &1.passed), do: :passed, else: :failed
        {:ok, Map.merge(attrs, %{status: status, checks: checks, cost_micros: cost + grading})}

      {:error, reason} ->
        {:ok, Map.merge(attrs, %{status: :error, error: reason, cost_micros: cost})}
    end
  end

  defp try_case(result, {:error, %{error: message}}) do
    execution = FlowExecutions.get_execution(result.execution_id)
    {:ok, %{status: :error, error: where(execution) <> message, cost_micros: cost(execution)}}
  end

  defp try_case(_result, {:ok, %{halted: true}}),
    do: {:ok, %{status: :error, error: "The flow stopped to wait"}}

  # The name of the step that failed, when it was a step
  defp where(execution) do
    failed = Enum.find(execution.node_executions, &(&1.status == "failed"))
    %{definition: definition} = FlowExecutions.load_plan(execution)

    case failed && Enum.find(definition["nodes"], &(&1["id"] == failed.node_id)) do
      %{"data" => %{"name" => name}} when name not in [nil, ""] -> "#{name}: "
      _no_name -> ""
    end
  end

  defp cost(execution) do
    for(node <- execution.node_executions, step <- node.steps, do: step.cost_micros || 0)
    |> Enum.sum()
  end

  defp ran(execution) do
    for node <- execution.node_executions,
        node.status == "completed",
        key <- [node.node_id | for(%{kind: "tool"} = step <- node.steps, do: step.name)],
        into: MapSet.new(),
        do: if(key == node.node_id, do: key, else: "#{node.node_id}:#{key}")
  end

  # The last case to end closes the run
  defp finish(result, attrs) do
    {:ok, _run} =
      Repo.transact(fn ->
        run = result.run_id |> QualityQueries.locked_run() |> Repo.one!()
        result |> Ecto.Changeset.change(attrs) |> Repo.update!()
        {waiting, passed, cost} = run.id |> QualityQueries.totals() |> Repo.one!()

        done =
          if waiting == 0, do: %{status: :completed, finished_at: DateTime.utc_now()}, else: %{}

        run
        |> Ecto.Changeset.change(Map.merge(done, %{passed: passed, cost_micros: cost}))
        |> Repo.update()
      end)

    Blackboex.Quality.broadcast(result.run.flow_id)
  end
end
