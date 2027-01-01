defmodule Blackboex.Eval.Bench do
  @moduledoc """
  Measures how well the AI builds, with a real provider: `mix blackboex.bench`.

  Each job goes through the same code as a request of a person, a few times, because the answer of a
  model changes. A change of a prompt or of the harness stays only when these numbers get better.

  - `right`: every hidden check passes
  - `wrong`: it says that it is done, and it is not. The worst for a person
  - `stopped`: it says that it could not finish, or that the result needs a review
  """

  alias Blackboex.Agent.CodePipeline
  alias Blackboex.Apis
  alias Blackboex.Eval.Bench.Grader
  alias Blackboex.Eval.Bench.Job
  alias Blackboex.FlowAgent.DefinitionPipeline
  alias Blackboex.FlowExecutor.Check
  alias Blackboex.Flows
  alias Blackboex.PlaygroundAgent.CodePipeline, as: PlaygroundPipeline
  alias Blackboex.Projects.Project

  @at_once 3
  @timeout :timer.minutes(25)

  @type result :: %{
          job: String.t(),
          kind: Job.kind(),
          verdict: :right | :wrong | :stopped,
          problems: [String.t()],
          artifact: term(),
          calls: non_neg_integer(),
          input_tokens: non_neg_integer(),
          output_tokens: non_neg_integer(),
          cost_micros: non_neg_integer(),
          seconds: float()
        }

  @doc """
  Runs each job `times` times. No job starts after the ones that ended cost `max_cost_micros`, so the
  list can be shorter. The calls are of the integration and of the limit of the project.
  """
  @spec run([Job.t()], Project.t(), integer(), pos_integer(), non_neg_integer()) :: [result()]
  def run(jobs, %Project{} = project, user_id, times, max_cost_micros) do
    spent = :counters.new(1, [])

    # All the jobs once, before any of them again
    1..times
    |> Enum.flat_map(fn _time -> jobs end)
    |> Task.async_stream(
      fn job ->
        if :counters.get(spent, 1) < max_cost_micros do
          result = run_job(job, project, user_id)
          :counters.add(spent, 1, result.cost_micros)
          result
        end
      end,
      max_concurrency: @at_once,
      timeout: @timeout,
      on_timeout: :kill_task
    )
    |> Enum.flat_map(fn
      {:ok, %{} = result} -> [result]
      _not_run -> []
    end)
  end

  @spec run_job(Job.t(), Project.t(), integer()) :: result()
  def run_job(%Job{} = job, %Project{} = project, user_id) do
    {:ok, usage} = Agent.start_link(fn -> [] end)
    subject = scratch(job.kind, project, user_id)

    opts = [
      project_id: project.id,
      organization_id: project.organization_id,
      user_id: user_id,
      on_usage: fn call -> Agent.update(usage, &[call | &1]) end
    ]

    try do
      {time, built} = :timer.tc(fn -> build(job, subject, opts) end)
      calls = Agent.get(usage, & &1)

      built
      |> grade(job, subject)
      |> Map.merge(%{
        job: job.id,
        kind: job.kind,
        calls: length(calls),
        input_tokens: sum(calls, :input_tokens),
        output_tokens: sum(calls, :output_tokens),
        cost_micros: sum(calls, :cost_micros),
        seconds: Float.round(time / 1_000_000, 1)
      })
    after
      delete(subject)
      Agent.stop(usage)
    end
  end

  # ── What a person does in the editor ─────────────────────────

  defp build(%Job{kind: :flow} = job, _flow, opts) do
    type = if job.before, do: :edit, else: :generate

    case DefinitionPipeline.run(type, job.request, job.before, opts) do
      {:ok, %{kind: :edit, definition: definition}} -> {Check.run(definition) == :ok, definition}
      other -> {false, other}
    end
  end

  defp build(%Job{kind: :api} = job, api, opts) do
    case CodePipeline.run(api, job.request, job.before || [], [], opts) do
      {:ok, result} -> {not Map.has_key?(result, :partial), result.files}
      error -> {false, error}
    end
  end

  defp build(%Job{kind: :playground} = job, _nothing, opts) do
    type = if job.before, do: :edit, else: :generate

    case PlaygroundPipeline.run(type, job.request, job.before, opts) do
      {:ok, %{code: code}} -> {true, code}
      error -> {false, error}
    end
  end

  defp grade({false, artifact}, _job, _subject),
    do: %{verdict: :stopped, problems: [], artifact: artifact}

  defp grade({true, artifact}, job, subject) do
    problems = Grader.problems(job, artifact, subject)
    verdict = if problems == [], do: :right, else: :wrong
    %{verdict: verdict, problems: problems, artifact: artifact}
  end

  # An execution and the usage of an API need one that exists
  defp scratch(:flow, project, user_id) do
    {:ok, flow} = project |> attrs(user_id) |> Flows.create_flow()
    flow
  end

  defp scratch(:api, project, user_id) do
    {:ok, api} = project |> attrs(user_id) |> Apis.create_api()
    api
  end

  defp scratch(:playground, _project, _user_id), do: nil

  defp attrs(project, user_id) do
    %{
      name: "Bench #{System.unique_integer([:positive])}",
      organization_id: project.organization_id,
      project_id: project.id,
      user_id: user_id
    }
  end

  defp delete(%Flows.Flow{} = flow), do: Flows.delete_flow(flow)
  defp delete(%Apis.Api{} = api), do: Apis.delete_api(api)
  defp delete(nil), do: :ok

  defp sum(calls, key), do: calls |> Enum.map(&(&1[key] || 0)) |> Enum.sum()

  # ── Report ───────────────────────────────────────────────────

  @doc "A table in Markdown: one line for each job, and one for each kind."
  @spec report([result()]) :: String.t()
  def report(results) do
    jobs = rows(results, & &1.job)
    kinds = rows(results, &"**#{&1.kind}**")

    Enum.join(
      [
        "| Job | Right | Wrong | Stopped | Calls | Tokens | Cost | Seconds |",
        "|---|---|---|---|---|---|---|---|" | jobs ++ kinds
      ],
      "\n"
    )
  end

  defp rows(results, name) do
    for {name, runs} <- results |> Enum.group_by(name) |> Enum.sort() do
      count = length(runs)
      verdicts = Enum.frequencies_by(runs, & &1.verdict)
      mean = fn key -> sum(runs, key) / count end
      tokens = round(mean.(:input_tokens)) + round(mean.(:output_tokens))
      cost = :erlang.float_to_binary(mean.(:cost_micros) / 1_000_000, decimals: 4)

      cells = [
        name,
        "#{verdicts[:right] || 0}/#{count}",
        verdicts[:wrong] || 0,
        verdicts[:stopped] || 0,
        Float.round(mean.(:calls), 1),
        tokens,
        "$#{cost}",
        round(mean.(:seconds))
      ]

      "| #{Enum.join(cells, " | ")} |"
    end
  end
end
