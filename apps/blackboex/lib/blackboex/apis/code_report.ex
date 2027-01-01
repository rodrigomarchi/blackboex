defmodule Blackboex.Apis.CodeReport do
  @moduledoc """
  What the checks say about the code of an API, for the Validation tab: format, style and tests.
  It informs and does not stop anything: only code that does not compile is refused.
  """

  alias Blackboex.CodeGen
  alias Blackboex.Testing.TestRunner

  @type file :: %{path: String.t(), content: String.t()}

  @doc "The report of code that compiles. `known` is the one of the agent, which ran the checks."
  @spec build([file()], [file()], map() | nil) :: map()
  def build(_sources, _tests, %{"tests" => _ran} = known),
    do: known |> Map.merge(%{"compilation" => "pass", "compilation_errors" => []}) |> overall()

  def build(sources, tests, _nothing_known) do
    checks = Enum.flat_map(sources, &lint/1)
    format = for {:format, issue} <- checks, do: issue
    style = for {:credo, issue} <- checks, do: issue

    %{
      "compilation" => "pass",
      "compilation_errors" => [],
      "format" => passed(format == []),
      "format_issues" => format,
      "credo" => passed(style == []),
      "credo_issues" => style
    }
    |> Map.merge(tests(Enum.filter(tests, &test?/1), sources))
    |> overall()
  end

  defp lint(%{path: path, content: content}) do
    for %{check: check, issues: issues} <- CodeGen.lint(content), issue <- issues do
      {check, "#{path}: #{issue}"}
    end
  end

  # A file with only comments has nothing to run
  defp test?(%{content: content}), do: content =~ ~r/^\s*test\s/m

  defp tests([], _sources), do: %{"tests" => "skipped", "test_results" => []}

  defp tests(tests, sources) do
    case TestRunner.run_files(tests, sources) do
      {:ok, results} ->
        %{
          "tests" => passed(Enum.all?(results, &(&1.status == "passed"))),
          "test_results" => Enum.map(results, &result(&1.name, &1.status, &1.error))
        }

      {:error, :compile_error, message} ->
        failed("The tests do not compile", message)

      {:error, :timeout} ->
        failed("The tests took too long", nil)

      {:error, :memory_exceeded} ->
        failed("The tests used too much memory", nil)
    end
  end

  defp failed(name, error),
    do: %{"tests" => "fail", "test_results" => [result(name, "failed", error)]}

  defp result(name, status, error), do: %{"name" => name, "status" => status, "error" => error}

  defp passed(true), do: "pass"
  defp passed(false), do: "fail"

  defp overall(report) do
    checks = Map.take(report, ~w(format credo tests))
    Map.put(report, "overall", passed("fail" not in Map.values(checks)))
  end
end
