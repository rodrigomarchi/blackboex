defmodule Blackboex.Agent.Pipeline.Validation do
  @moduledoc """
  The steps that check what the LLM wrote: format, compile, lint and run the tests.

  When a check fails, the LLM receives all the files and the error, and answers with edits
  (`Blackboex.Agent.FixPrompts`). Each check can ask for three fixes, and `Budget` limits the
  calls of the whole run.
  """

  alias Blackboex.Agent.FixPrompts
  alias Blackboex.Agent.Pipeline.Budget
  alias Blackboex.Agent.Pipeline.Generation
  alias Blackboex.Apis.Api
  alias Blackboex.CodeGen.Compiler
  alias Blackboex.CodeGen.Linter
  alias Blackboex.Testing.TestRunner

  @max_fix_attempts 3

  @type broadcast_fn :: (term() -> :ok)
  @type file_entry :: Generation.file_entry()
  @type llm_ctx :: Budget.llm_ctx()

  # What does not change while the steps try again
  @typep context :: %{
           api: Api.t(),
           llm: llm_ctx(),
           broadcast: broadcast_fn(),
           run_id: String.t() | nil
         }

  @doc """
  Formats and compiles the source files together, with the help of the LLM when they do not
  compile. Lint problems are only warnings.
  """
  @spec step_validate_and_fix_files(
          Api.t(),
          [file_entry()],
          llm_ctx(),
          broadcast_fn(),
          String.t() | nil
        ) :: {:ok, [file_entry()]} | {:error, String.t() | :budget_exhausted}
  def step_validate_and_fix_files(api, source_files, llm_ctx, broadcast, run_id) do
    compile(context(api, llm_ctx, broadcast, run_id), source_files, 0)
  end

  @doc """
  Runs the tests, with the help of the LLM when they fail. The fix can change the tests and
  the source files, so both come back.
  """
  @spec step_run_and_fix_test_files(
          Api.t(),
          [file_entry()],
          [file_entry()],
          llm_ctx(),
          broadcast_fn(),
          String.t() | nil
        ) ::
          {:ok, [file_entry()], [file_entry()]} | {:error, String.t() | :budget_exhausted}
  def step_run_and_fix_test_files(api, source_files, test_files, llm_ctx, broadcast, run_id) do
    run_tests(context(api, llm_ctx, broadcast, run_id), source_files, test_files, 0)
  end

  defp context(api, llm_ctx, broadcast, run_id),
    do: %{api: api, llm: llm_ctx, broadcast: broadcast, run_id: run_id}

  # ── Compile ────────────────────────────────────────────────────

  @spec compile(context(), [file_entry()], non_neg_integer()) ::
          {:ok, [file_entry()]} | {:error, String.t() | :budget_exhausted}
  defp compile(ctx, files, attempt) do
    files = Enum.map(files, &format/1)
    start(ctx, %{step: :compiling})

    case Compiler.compile_files(ctx.api, files) do
      {:ok, _module} ->
        finish(ctx, :compiling, true, "Compiled #{length(files)} files")
        lint(ctx, files)
        {:ok, files}

      {:error, {_kind, reason}} ->
        errors = reason |> List.wrap() |> Enum.join("\n")
        finish(ctx, :compiling, false, errors)
        fix_compilation(ctx, files, errors, attempt)
    end
  end

  defp fix_compilation(_ctx, _files, errors, @max_fix_attempts),
    do: {:error, "The code does not compile after #{@max_fix_attempts} fixes: #{errors}"}

  defp fix_compilation(ctx, files, errors, attempt) do
    prompt = FixPrompts.fix_compilation(files, errors, Budget.get_context_log())

    with {:ok, fixed} <- ask_fix(ctx, :fixing_compilation, prompt, files, attempt) do
      compile(ctx, fixed, attempt + 1)
    end
  end

  defp format(file) do
    case Linter.auto_format(file.content) do
      {:ok, formatted} -> %{file | content: formatted}
      {:error, _reason} -> file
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

  @spec run_tests(context(), [file_entry()], [file_entry()], non_neg_integer()) ::
          {:ok, [file_entry()], [file_entry()]} | {:error, String.t() | :budget_exhausted}
  defp run_tests(ctx, source_files, test_files, attempt) do
    start(ctx, %{step: :running_tests})

    case test_outcome(TestRunner.run_files(test_files, source_files)) do
      {:passed, content} ->
        finish(ctx, :running_tests, true, content)
        {:ok, source_files, test_files}

      {:failed, failures} ->
        finish(ctx, :running_tests, false, failures)
        fix_tests(ctx, source_files, test_files, failures, attempt)

      {:stopped, reason} ->
        finish(ctx, :running_tests, false, reason)
        {:error, reason}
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

  defp test_outcome({:error, :timeout}), do: {:stopped, "Tests timed out"}
  defp test_outcome({:error, :memory_exceeded}), do: {:stopped, "Tests exceeded memory limit"}

  defp fix_tests(_ctx, _source_files, _test_files, failures, @max_fix_attempts),
    do: {:error, "The tests fail after #{@max_fix_attempts} fixes: #{failures}"}

  defp fix_tests(ctx, source_files, test_files, failures, attempt) do
    files = source_files ++ test_files
    prompt = FixPrompts.fix_tests(files, failures, Budget.get_context_log())

    with {:ok, fixed} <- ask_fix(ctx, :fixing_tests, prompt, files, attempt),
         {fixed_source, fixed_tests} = Enum.split(fixed, length(source_files)),
         {:ok, fixed_source} <- compile_when_changed(ctx, source_files, fixed_source) do
      run_tests(ctx, fixed_source, Enum.map(fixed_tests, &format/1), attempt + 1)
    end
  end

  defp compile_when_changed(_ctx, files, files), do: {:ok, files}
  defp compile_when_changed(ctx, _before, files), do: compile(ctx, files, 0)

  # ── Shared ─────────────────────────────────────────────────────

  defp ask_fix(ctx, step, {system, prompt}, files, attempt) do
    start(ctx, %{step: step, attempt: attempt + 1})

    with {:ok, answer} <- Budget.guarded_llm_call(ctx.llm, prompt, system) do
      content = "Fix applied (attempt #{attempt + 1})"
      Budget.log_step(to_string(step), :pass, content)
      ctx.broadcast.({:step_completed, %{step: step, content: content}})
      {:ok, Generation.apply_path_annotated_edits(files, answer)}
    end
  end

  defp start(ctx, event) do
    ctx.broadcast.({:step_started, event})
    Budget.touch_run(ctx.run_id)
  end

  defp finish(ctx, step, success?, content) do
    Budget.log_step(to_string(step), if(success?, do: :pass, else: :fail), content)
    ctx.broadcast.({:step_completed, %{step: step, success: success?, content: content}})
  end
end
