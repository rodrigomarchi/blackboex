defmodule Blackboex.Eval.Bench do
  @moduledoc """
  Measures how well the AI builds, with a real provider: `mix blackboex.bench`.

  Each job goes through the same code as a request of a person. A change of a prompt or of the
  harness stays only when these numbers get better. What passed is not paid for again (`pending/2`).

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
  alias Blackboex.Tables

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

  @typedoc "The name of each job that passed, with the version of it that did."
  @type passed :: %{String.t() => non_neg_integer()}

  @doc """
  Runs the jobs one at a time, and stops at the first one that is not right: look at it, correct it,
  and only then run again. Nothing starts after the cost gets to `max_cost_micros`.
  """
  @spec run([Job.t()], Project.t(), integer(), non_neg_integer()) :: [result()]
  def run(jobs, %Project{} = project, user_id, max_cost_micros) do
    jobs
    |> Enum.reduce_while([], fn job, results ->
      if sum(results, :cost_micros) < max_cost_micros do
        result = run_job(job, project, user_id)
        {if(result.verdict == :right, do: :cont, else: :halt), [result | results]}
      else
        {:halt, results}
      end
    end)
    |> Enum.reverse()
  end

  @doc "The jobs that did not pass yet, as they are now."
  @spec pending([Job.t()], passed()) :: [Job.t()]
  def pending(jobs, passed), do: Enum.reject(jobs, &(passed[&1.id] == version(&1)))

  @doc "What passed until now: adds what is right, and takes out what is not anymore."
  @spec passed(passed(), [Job.t()], [result() | map()]) :: passed()
  def passed(passed, jobs, results) do
    Enum.reduce(results, passed, fn result, passed ->
      if result.verdict == :right,
        do: Map.put(passed, result.job, version(Enum.find(jobs, &(&1.id == result.job)))),
        else: Map.delete(passed, result.job)
    end)
  end

  # Another request, or other checks, make it another job
  defp version(%Job{tables: []} = job), do: hash(Map.delete(job, :tables))
  defp version(job), do: hash(job)

  defp hash(job), do: :erlang.phash2(job, 4_294_967_296)

  @spec run_job(Job.t(), Project.t(), integer()) :: result()
  def run_job(%Job{} = job, %Project{} = project, user_id) do
    {:ok, usage} = Agent.start_link(fn -> [] end)
    subject = scratch(job.kind, project, user_id)
    tables = Enum.map(job.tables, &table(&1, project))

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
      Enum.each(tables, &Tables.delete/1)
      Agent.stop(usage)
    end
  end

  # ── What a person does in the editor ─────────────────────────

  defp build(%Job{kind: :flow} = job, flow, opts) do
    type = if job.before, do: :edit, else: :generate

    case DefinitionPipeline.run(type, job.request, job.before, [flow: flow] ++ opts) do
      {:ok, %{partial: true} = result} ->
        {false, %{stopped: result.summary, flow: result.definition}}

      {:ok, %{kind: :edit, definition: definition}} ->
        {Check.run(definition) == :ok, definition}

      other ->
        {false, other}
    end
  end

  defp build(%Job{kind: :api} = job, api, opts) do
    case CodePipeline.run(api, job.request, job.before || [], [], opts) do
      {:ok, %{partial: true} = result} -> {false, %{stopped: result.summary, files: result.files}}
      {:ok, %{files: files}} -> {true, files}
      other -> {false, other}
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

  defp table(%{rows: rows} = attrs, project) do
    {:ok, table} = Tables.create(project, Map.delete(attrs, :rows))
    {:ok, _count} = Tables.insert_rows(table, rows)
    table
  end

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
