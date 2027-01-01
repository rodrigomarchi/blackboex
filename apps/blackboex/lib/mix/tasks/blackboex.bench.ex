defmodule Mix.Tasks.Blackboex.Bench do
  @shortdoc "Measures how well the AI builds, with the real provider of a project (costs money)"

  @moduledoc """
  Runs `Blackboex.Eval.Bench` and prints a table. It calls the provider of the project, so it costs
  money. It never runs in the CI.

      mix blackboex.bench --project SLUG --only flow_cart [--max-cost 0.10] [--out results.json] [--again]

  `--only` takes names of jobs and kinds (`flow`, `api`, `playground`). `--out` keeps what was built and
  the problems of each one.

  One job at a time, and it stops at the first one that is not right: look at it, correct it, and only then
  run again. What passed is in `docs/bench-passed.json` and does not run again: use `--again` only after a
  change in how that kind is built, or with another model. After `--max-cost` dollars (0.10 by default) no other job starts.
  """

  use Mix.Task

  import Ecto.Query, only: [from: 2]

  alias Blackboex.Eval.Bench
  alias Blackboex.Eval.Bench.Jobs
  alias Blackboex.Projects.Project
  alias Blackboex.Projects.ProjectMembership
  alias Blackboex.Repo

  @passed "docs/bench-passed.json"

  @requirements ["app.start"]

  @impl Mix.Task
  @spec run([String.t()]) :: :ok
  def run(args) do
    {opts, [], []} =
      OptionParser.parse(args,
        strict: [project: :string, only: :string, max_cost: :float, out: :string, again: :boolean]
      )

    Logger.configure(level: :warning)
    project = Repo.one!(from p in Project, where: p.slug == ^Keyword.fetch!(opts, :project))

    user_id =
      Repo.one!(
        from m in ProjectMembership,
          where: m.project_id == ^project.id,
          limit: 1,
          select: m.user_id
      )

    asked = jobs(opts[:only])
    # Without the file it stops here, and does not pay for everything again
    passed = @passed |> File.read!() |> Jason.decode!()
    jobs = if opts[:again], do: asked, else: Bench.pending(asked, passed)
    if jobs != asked, do: Mix.shell().info("Passed before, not repeated: #{names(asked -- jobs)}")

    max_cost = round((opts[:max_cost] || 0.10) * 1_000_000)
    results = Bench.run(jobs, project, user_id, max_cost)
    write_passed(Bench.passed(passed, jobs, results))
    if opts[:out], do: File.write!(opts[:out], Jason.encode!(Enum.map(results, &plain/1)))

    for %{problems: [_ | _]} = result <- results,
        do: Mix.shell().info("#{result.job}: #{Enum.join(result.problems, "\n  ")}")

    Mix.shell().info("\n" <> Bench.report(results))
    left = length(jobs) - length(results)
    if left > 0, do: Mix.shell().info("#{left} did not run")
  end

  defp names(jobs), do: Enum.map_join(jobs, ", ", & &1.id)

  # In order, so that the change in the repository is small
  defp write_passed(passed) do
    ordered = passed |> Enum.sort() |> Jason.OrderedObject.new()
    File.write!(@passed, Jason.encode!(ordered, pretty: true) <> "\n")
  end

  defp jobs(nil), do: Jobs.all()

  defp jobs(only) do
    names = String.split(only, ",")
    Enum.filter(Jobs.all(), &(&1.id in names or to_string(&1.kind) in names))
  end

  defp plain(%{artifact: artifact} = result) when is_tuple(artifact),
    do: %{result | artifact: inspect(artifact)}

  defp plain(result), do: result
end
