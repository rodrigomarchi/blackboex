defmodule Blackboex.Quality do
  @moduledoc """
  Tests of the quality of what a flow answers.

  A case is an input and what a good answer has. A run tries all the cases on a version of the
  flow, and can be compared with the run before. Nothing outside of the flow is called, except the
  AI: what the other steps and the tools answer is in the case.
  """

  alias Blackboex.Files
  alias Blackboex.FlowExecutions.FlowExecution
  alias Blackboex.FlowExecutor
  alias Blackboex.Flows.Flow
  alias Blackboex.Quality.QualityQueries
  alias Blackboex.Quality.Run
  alias Blackboex.Quality.Runs
  alias Blackboex.Quality.TestCase
  alias Blackboex.Repo

  import Ecto.Query, only: [limit: 2]

  # Each one costs an AI call, or many
  @max_cases 50

  @type change :: :better | :worse | :same | :new

  # ── Cases ────────────────────────────────────────────────────

  @spec max_cases() :: pos_integer()
  def max_cases, do: @max_cases

  @spec list_cases(Flow.t()) :: [TestCase.t()]
  def list_cases(%Flow{id: id}), do: id |> QualityQueries.cases() |> Repo.all()

  @spec get_case(Flow.t(), String.t()) :: TestCase.t() | nil
  def get_case(%Flow{id: flow_id}, id) do
    case Ecto.UUID.cast(id) do
      {:ok, id} -> Repo.get_by(TestCase, id: id, flow_id: flow_id)
      :error -> nil
    end
  end

  @spec change_case(TestCase.t(), map()) :: Ecto.Changeset.t()
  def change_case(test_case, attrs \\ %{}), do: TestCase.changeset(test_case, attrs)

  @spec create_case(Flow.t(), map(), integer() | nil) ::
          {:ok, TestCase.t()} | {:error, Ecto.Changeset.t() | :too_many}
  def create_case(%Flow{} = flow, attrs, user_id) do
    if flow.id |> QualityQueries.cases() |> Repo.aggregate(:count) >= @max_cases,
      do: {:error, :too_many},
      else:
        save(
          %TestCase{flow_id: flow.id, project_id: flow.project_id, created_by_id: user_id},
          attrs
        )
  end

  @doc """
  Saves the examples of a change that a person accepted, and says how many. One that the flow already
  has is not saved again, and nothing is saved over `max_cases/0`.
  """
  @spec keep_examples(Flow.t(), [map()], integer() | nil) :: non_neg_integer()
  def keep_examples(%Flow{} = flow, examples, user_id) do
    known = list_cases(flow)

    Enum.count(examples, fn example ->
      example = Map.update!(example, "name", &String.slice(&1, 0, 200))

      not Enum.any?(known, &same_case?(&1, example)) and
        match?({:ok, _saved}, create_case(flow, example, user_id))
    end)
  end

  defp same_case?(test_case, example) do
    has = MapSet.new(test_case.checks, &{&1.kind, &1.field || "", &1.value})

    test_case.input == example["input"] and
      Enum.all?(example["checks"] || [], &({&1["kind"], &1["field"], &1["value"]} in has))
  end

  @spec update_case(TestCase.t(), map()) :: {:ok, TestCase.t()} | {:error, Ecto.Changeset.t()}
  def update_case(%TestCase{} = test_case, attrs), do: save(test_case, attrs)

  defp save(test_case, attrs) do
    result =
      Repo.transact(fn ->
        with {:ok, saved} <- test_case |> TestCase.changeset(attrs) |> Repo.insert_or_update() do
          :ok = Files.use_in_case(saved)
          {:ok, saved}
        end
      end)

    with {:ok, saved} <- result do
      broadcast(saved.flow_id)
      {:ok, saved}
    end
  end

  @spec delete_case(TestCase.t()) :: :ok
  def delete_case(%TestCase{} = test_case) do
    {:ok, _deleted} = Repo.delete(test_case, stale_error_field: :id)
    broadcast(test_case.flow_id)
  end

  @doc "A case with what a flow received in an execution, and what the outside answered."
  @spec case_from(FlowExecution.t(), Flow.t()) :: TestCase.t()
  def case_from(%FlowExecution{} = execution, %Flow{} = flow) do
    %TestCase{
      flow_id: flow.id,
      project_id: flow.project_id,
      input: execution.input,
      request: execution.shared_state["request"],
      answers: FlowExecutor.answers(execution, flow.definition)
    }
  end

  # ── Runs ─────────────────────────────────────────────────────

  defdelegate start_run(flow, version, user_id), to: Runs, as: :start
  defdelegate run_case(result_id), to: Runs

  @doc "The last runs, the newest one first."
  @spec list_runs(Flow.t(), pos_integer()) :: [Run.t()]
  def list_runs(%Flow{id: id}, count \\ 20),
    do: id |> QualityQueries.runs() |> limit(^count) |> Repo.all()

  @doc "With the results, in the order of the cases, and who started it."
  @spec load_results(Run.t()) :: Run.t()
  def load_results(%Run{id: id, flow_id: flow_id}) do
    flow_id
    |> QualityQueries.runs()
    |> QualityQueries.with_results()
    |> Repo.get!(id)
    |> Repo.preload(:created_by)
  end

  @doc "The run before this one, with its results."
  @spec run_before(Run.t()) :: Run.t() | nil
  def run_before(%Run{} = run),
    do: run |> QualityQueries.before() |> QualityQueries.with_results() |> Repo.one()

  @doc "How each case of a run changed since the run before, by the id of the case."
  @spec changes(Run.t(), Run.t() | nil) :: %{Ecto.UUID.t() => change()}
  def changes(%Run{}, nil), do: %{}

  def changes(%Run{results: results}, %Run{results: before}) do
    before = Map.new(before, &{&1.case_id, &1.status == :passed})

    for %{status: status, case_id: id} when status != :waiting <- results,
        into: %{},
        do: {id, change(before[id], status == :passed)}
  end

  defp change(nil, _now), do: :new
  defp change(same, same), do: :same
  defp change(false, true), do: :better
  defp change(true, false), do: :worse

  # ── Who watches ──────────────────────────────────────────────

  @doc "Sends `:quality_changed` when a case or a run of the flow changes."
  @spec subscribe(Ecto.UUID.t()) :: :ok | {:error, term()}
  def subscribe(flow_id), do: Phoenix.PubSub.subscribe(Blackboex.PubSub, topic(flow_id))

  @spec broadcast(Ecto.UUID.t()) :: :ok
  def broadcast(flow_id) do
    Phoenix.PubSub.broadcast(Blackboex.PubSub, topic(flow_id), :quality_changed)
    :ok
  end

  defp topic(flow_id), do: "quality:#{flow_id}"
end
