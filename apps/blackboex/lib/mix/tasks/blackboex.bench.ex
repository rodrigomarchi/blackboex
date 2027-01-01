defmodule Mix.Tasks.Blackboex.Bench do
  @shortdoc "Measures how well the AI builds, with the real provider of a project (costs money)"

  @moduledoc """
  Runs `Blackboex.Eval.Bench` and prints a table. It calls the provider of the project, so it costs
  money. It never runs in the CI.

      mix blackboex.bench --project SLUG --only flow_cart [--times 1] [--max-cost 0.10] [--out results.json]

  `--only` takes names of jobs and kinds (`flow`, `api`, `playground`). `--out` keeps what was built and
  the problems of each one.

  Spend little: try what changed, once, and repeat only what fails or is in doubt. After `--max-cost`
  dollars (0.10 by default) no other job starts.
  """

  use Mix.Task

  import Ecto.Query, only: [from: 2]

  alias Blackboex.Eval.Bench
  alias Blackboex.Eval.Bench.Jobs
  alias Blackboex.Projects.Project
  alias Blackboex.Projects.ProjectMembership
  alias Blackboex.Repo

  @requirements ["app.start"]

  @impl Mix.Task
  @spec run([String.t()]) :: :ok
  def run(args) do
    {opts, [], []} =
      OptionParser.parse(args,
        strict: [project: :string, only: :string, times: :integer, max_cost: :float, out: :string]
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

    jobs = jobs(opts[:only])
    times = opts[:times] || 1
    max_cost = round((opts[:max_cost] || 0.10) * 1_000_000)
    results = Bench.run(jobs, project, user_id, times, max_cost)
    if opts[:out], do: File.write!(opts[:out], Jason.encode!(Enum.map(results, &plain/1)))

    for %{problems: [_ | _]} = result <- results,
        do: Mix.shell().info("#{result.job}: #{Enum.join(result.problems, "\n  ")}")

    Mix.shell().info("\n" <> Bench.report(results))
    left = length(jobs) * times - length(results)
    if left > 0, do: Mix.shell().info("#{left} did not run: the limit of cost, or no time")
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
