defmodule Blackboex.Agent.Checks do
  @moduledoc """
  Decides if the code of an API is good: it compiles all the files together and runs the tests. Nothing here
  asks the model, or touches the code that answers the calls of the API.
  """

  alias Blackboex.Agent.Answer
  alias Blackboex.Apis.Api
  alias Blackboex.CodeGen
  alias Blackboex.CodeGen.Linter
  alias Blackboex.Testing.TestRunner

  @type tested :: %{passed: non_neg_integer(), failed: [String.t()], report: String.t()}

  @doc "Formats the files, but not the ones in `kept`: what a person wrote and nobody changed stays as it is."
  @spec format([Answer.file()], [Answer.file()]) :: [Answer.file()]
  def format(files, kept) do
    Enum.map(files, fn file ->
      with false <- file in kept,
           {:ok, formatted} <- Linter.auto_format(file.content) do
        %{file | content: formatted}
      else
        _stays -> file
      end
    end)
  end

  @spec compile(Api.t(), [Answer.file()]) :: :ok | {:error, String.t()}
  def compile(api, files) do
    with {:error, {_kind, reason}} <- CodeGen.check_files(api, files),
         do: {:error, reason |> List.wrap() |> Enum.join("\n")}
  end

  @doc "What the linter says. It is only advice, so it stops nothing."
  @spec lint([Answer.file()]) :: String.t()
  def lint(files) do
    issues =
      for file <- files,
          %{status: status, issues: issues} <- Linter.run_all(file.content),
          status in [:warn, :error],
          issue <- issues,
          do: "- #{file.path}: #{issue}"

    if issues == [],
      do: "Lint passed",
      else: "Lint passed with warnings\n" <> Enum.join(issues, "\n")
  end

  @doc "Runs the tests. `failed` has the names, and `report` also what came."
  @spec test([Answer.file()], [Answer.file()]) :: tested()
  def test(source, tests) do
    case TestRunner.run_files(tests, source) do
      {:ok, results} -> tested(results)
      {:error, :compile_error, message} -> stopped("The tests do not compile: #{message}")
      {:error, :timeout} -> stopped("The tests took too long and were stopped")
      {:error, :memory_exceeded} -> stopped("The tests used too much memory and were stopped")
    end
  end

  defp stopped(report), do: %{passed: 0, failed: ["all"], report: report}

  defp tested(results) do
    {passed, failed} = Enum.split_with(results, &(&1.status == "passed"))

    lines =
      Enum.map(passed, &"  ✓ #{&1.name}") ++
        Enum.map(failed, &"FAIL: #{&1.name}\n  Error: #{&1.error}")

    total = length(results)
    count = "#{total} tests, #{length(passed)} passed, #{length(failed)} failed."

    %{
      passed: length(passed),
      failed: Enum.map(failed, & &1.name),
      report: Enum.join([count, "" | lines], "\n")
    }
  end
end
