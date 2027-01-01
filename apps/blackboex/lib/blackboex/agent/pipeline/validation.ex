defmodule Blackboex.Agent.Pipeline.Validation do
  @moduledoc """
  The steps that check what the model wrote: format, compile, lint and run the tests.

  When a check fails, the model gets all the files and the error, and answers with edits
  (`Blackboex.Agent.FixPrompts`). Each check can ask for three fixes, and `Budget` limits the
  calls of the whole run. Nothing here touches the code that answers the calls of the API.
  """

  alias Blackboex.Agent.FixPrompts
  alias Blackboex.Agent.Pipeline.Budget
  alias Blackboex.Agent.Pipeline.Edits
  alias Blackboex.Agent.Pipeline.Generation
  alias Blackboex.CodeGen
  alias Blackboex.CodeGen.Linter
  alias Blackboex.Testing.TestRunner

  @max_fix_attempts 3

  @type file :: Generation.file()
  @type context :: Generation.context()

  @doc "Formats and compiles the source files together. Lint problems are only warnings."
  @spec compile(context(), [file()]) :: {:ok, [file()]} | {:error, String.t()}
  def compile(ctx, files) do
    with {:ok, files} <- compile(ctx, files, 0, "") do
      ctx.ready.(files, [])
      {:ok, files}
    end
  end

  @doc """
  Runs the tests. A fix can change the tests and the source files, so both come back: also when
  they still fail, with the last code that compiled.
  """
  @spec run_tests(context(), [file()], [file()]) ::
          {:ok, [file()], [file()]} | {:error, String.t(), [file()], [file()]}
  def run_tests(ctx, source, tests), do: run_tests(ctx, source, tests, 0, "")

  # ── Compile ────────────────────────────────────────────────────

  # `note` has the edits of the last fix that were not applied
  defp compile(ctx, files, attempt, note) do
    files = Enum.map(files, &format(&1, ctx))
    start(ctx, %{step: :compiling})

    case CodeGen.check_files(ctx.api, files) do
      :ok ->
        finish(ctx, :compiling, true, "Compiled #{length(files)} files")
        lint(ctx, files)
        {:ok, files}

      {:error, {_kind, reason}} ->
        errors = reason |> List.wrap() |> Enum.join("\n")
        finish(ctx, :compiling, false, errors)
        fix_compilation(ctx, files, errors, attempt, note)
    end
  end

  defp fix_compilation(_ctx, _files, errors, @max_fix_attempts, _note),
    do: {:error, "The code does not compile after #{@max_fix_attempts} fixes: #{errors}"}

  defp fix_compilation(ctx, files, errors, attempt, note) do
    prompt = FixPrompts.fix_compilation(files, errors <> note, Budget.log())

    with {:ok, fixed, note} <- ask_fix(ctx, :fixing_compilation, prompt, files, attempt),
         do: compile(ctx, fixed, attempt + 1, note)
  end

  # What a person wrote and the model did not change stays as it is
  defp format(file, ctx) do
    with false <- file in ctx.source or file in ctx.tests,
         {:ok, formatted} <- Linter.auto_format(file.content) do
      %{file | content: formatted}
    else
      _stays -> file
    end
  end

  defp lint(ctx, files) do
    start(ctx, %{step: :linting})

    content =
      case Enum.flat_map(files, &lint_issues/1) do
        [] -> "Lint passed"
        issues -> "Lint passed with warnings\n" <> Enum.join(issues, "\n")
      end

    finish(ctx, :linting, true, content)
  end

  defp lint_issues(file) do
    for %{status: status, issues: issues} <- Linter.run_all(file.content),
        status in [:warn, :error],
        issue <- issues,
        do: "- #{file.path}: #{issue}"
  end

  # ── Tests ──────────────────────────────────────────────────────

  defp run_tests(ctx, source, tests, attempt, note) do
    ctx.ready.(source, tests)
    start(ctx, %{step: :running_tests})

    case test_outcome(TestRunner.run_files(tests, source)) do
      {:passed, content} ->
        finish(ctx, :running_tests, true, content)
        {:ok, source, tests}

      {:failed, failures} ->
        finish(ctx, :running_tests, false, failures)
        fix_tests(ctx, source, tests, failures <> note, attempt)
    end
  end

  defp test_outcome({:ok, results}) do
    total = length(results)

    case Enum.reject(results, &(&1.status == "passed")) do
      [] ->
        names = Enum.map_join(results, "\n", &"  ✓ #{&1.name}")
        {:passed, "#{names}\n\n#{total} tests, #{total} passed, 0 failed."}

      failed ->
        count = length(failed)
        details = Enum.map_join(failed, "\n", &"FAIL: #{&1.name}\n  Error: #{&1.error}")
        {:failed, "#{total} tests, #{total - count} passed, #{count} failed.\n\n#{details}"}
    end
  end

  defp test_outcome({:error, :compile_error, message}),
    do: {:failed, "The tests do not compile: #{message}"}

  defp test_outcome({:error, :timeout}), do: {:failed, "The tests took too long and were stopped"}

  defp test_outcome({:error, :memory_exceeded}),
    do: {:failed, "The tests used too much memory and were stopped"}

  defp fix_tests(_ctx, source, tests, _failures, @max_fix_attempts),
    do: {:error, "Its tests still fail after #{@max_fix_attempts} fixes", source, tests}

  defp fix_tests(ctx, source, tests, failures, attempt) do
    files = source ++ tests
    prompt = FixPrompts.fix_tests(files, failures, Budget.log())

    with {:ok, fixed, note} <- ask_fix(ctx, :fixing_tests, prompt, files, attempt),
         {fixed_source, fixed_tests} = Enum.split(fixed, length(source)),
         {:ok, fixed_source} <- compile_when_changed(ctx, source, fixed_source) do
      run_tests(ctx, fixed_source, Enum.map(fixed_tests, &format(&1, ctx)), attempt + 1, note)
    else
      {:error, reason} -> {:error, reason, source, tests}
    end
  end

  defp compile_when_changed(_ctx, files, files), do: {:ok, files}
  defp compile_when_changed(ctx, _before, files), do: compile(ctx, files, 0, "")

  # ── Shared ─────────────────────────────────────────────────────

  defp ask_fix(ctx, step, {system, prompt}, files, attempt) do
    start(ctx, %{step: step, attempt: attempt + 1})

    case Budget.call(ctx.llm, prompt, system) do
      {:ok, answer} ->
        {fixed, problems} = Edits.apply(files, answer)
        content = Enum.join(["Fix #{attempt + 1}#{changed(files, fixed)}" | problems], "\n")
        finish(ctx, step, fixed != files, content)
        {:ok, fixed, note(problems)}

      {:error, reason} ->
        ctx.broadcast.({:step_failed, %{step: step, error: reason}})
        {:error, reason}
    end
  end

  defp changed(files, files), do: " changed nothing"
  defp changed(files, fixed), do: " changed " <> Enum.map_join(fixed -- files, ", ", & &1.path)

  defp note([]), do: ""
  defp note(problems), do: "\n\nAbout your last fix:\n" <> Enum.join(problems, "\n")

  defp start(ctx, event) do
    ctx.broadcast.({:step_started, event})
    ctx.touch.()
  end

  defp finish(ctx, step, success?, content) do
    Budget.log_step(step, if(success?, do: :pass, else: :fail), content)
    ctx.broadcast.({:step_completed, %{step: step, success: success?, content: content}})
  end
end
