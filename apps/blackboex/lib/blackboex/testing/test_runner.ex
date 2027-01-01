defmodule Blackboex.Testing.TestRunner do
  @moduledoc """
  Executes ExUnit test code in an isolated process with timeout and memory limits.

  With `:source_files`, or `:handler_code` when there is only the handler, the code of the API
  becomes a `Handler` module, so tests can call `Handler.handle(params)`. It is built in the same
  way as the one that answers the calls (`CodeGen.SourceFiles`).

  Tests never see the project env vars. They set their own with `put_env/2`, and each
  test starts with none.
  """

  alias Blackboex.CodeGen.ASTHardener
  alias Blackboex.CodeGen.ASTValidator
  alias Blackboex.CodeGen.HandlerRuntime
  alias Blackboex.CodeGen.HandlerTables
  alias Blackboex.CodeGen.SourceFiles
  alias Blackboex.CodeGen.UserCode
  alias Blackboex.LLM.SecurityConfig

  require Logger

  @default_timeout 30_000
  @max_timeout 60_000
  @max_heap_size 20_000_000
  @max_heap_cap 50_000_000
  @max_error_length 500
  @test_modules ~w(ExUnit.Case ExUnit.Assertions ExUnit.AssertionError)

  @type file_entry :: %{
          required(:path) => String.t(),
          required(:content) => String.t(),
          optional(:file_type) => String.t()
        }

  @type test_result :: %{
          name: String.t(),
          status: String.t(),
          duration_ms: non_neg_integer(),
          error: String.t() | nil
        }

  @spec run_files(
          [file_entry()],
          [file_entry()],
          keyword()
        ) ::
          {:ok, [test_result()]}
          | {:error, :compile_error, String.t()}
          | {:error, :timeout}
          | {:error, :memory_exceeded}
  def run_files(test_files, source_files, opts \\ [])
      when is_list(test_files) and is_list(source_files) do
    test_files
    |> Enum.map_join("\n\n", & &1.content)
    |> run(Keyword.put(opts, :source_files, source_files))
  end

  @spec run(String.t(), keyword()) ::
          {:ok, [test_result()]}
          | {:error, :compile_error, String.t()}
          | {:error, :timeout}
          | {:error, :memory_exceeded}
  def run(test_code, opts \\ []) do
    # Tests can run at the same time, so each run has its own name for the handler
    name = "Handler_#{System.unique_integer([:positive])}"
    files = opts[:source_files] || handler_file(opts[:handler_code])
    modules = Enum.flat_map(files, &ASTValidator.defined_modules(&1.content || ""))
    handler_modules = ["Handler" | modules ++ Enum.map(modules, &"Handler.#{&1}")]

    with {:ok, handler} <- build_handler(name, files),
         {:ok, _ast} <-
           ASTValidator.validate(test_code,
             modules: handler_modules,
             allowed_modules: SecurityConfig.allowed_modules() ++ @test_modules
           ) do
      execute_tests(inside(test_code, name, modules), handler, opts)
    else
      {:error, reasons} -> {:error, :compile_error, Enum.join(reasons, "; ")}
    end
  end

  # The tests of all the APIs use the same names, so they stay inside the name of this run. They
  # see the code of the API as `Handler`, and its modules with and without it. All in the first
  # line, so the numbers of the lines in the errors are the ones of the tests
  defp inside(test_code, name, modules) do
    aliases =
      Enum.map(modules, &"alias #{name}.#{&1}, warn: false; ") ++
        ["alias #{name}, as: Handler, warn: false; "]

    "defmodule #{name}.Suite do #{aliases} #{test_code}\nend"
  end

  defp handler_file(nil), do: []
  defp handler_file(code), do: [%{path: "/src/handler.ex", content: code}]

  # The same way as the compiler
  defp build_handler(_name, []), do: {:ok, nil}

  defp build_handler(name, files) do
    with {:ok, %{before: before, body: body}} <- SourceFiles.build(name, files) do
      module = "defmodule #{name} do\n#{body}\nend\n"
      {:ok, HandlerRuntime.with_import(before <> "\n\n" <> module)}
    end
  end

  defp execute_tests(test_code, handler, opts) do
    timeout = opts |> Keyword.get(:timeout, @default_timeout) |> min(@max_timeout)
    max_heap = opts |> Keyword.get(:max_heap_size, @max_heap_size) |> min(@max_heap_cap)

    task =
      Task.Supervisor.async_nolink(
        Blackboex.SandboxTaskSupervisor,
        fn ->
          Process.flag(:max_heap_size, %{size: max_heap, kill: true, error_logger: true})
          run_in_process(test_code, handler)
        end
      )

    case Task.yield(task, timeout) || Task.shutdown(task, :brutal_kill) do
      {:ok, result} ->
        result

      {:exit, :killed} ->
        {:error, :memory_exceeded}

      {:exit, reason} ->
        Logger.warning("Test runner process exited: #{inspect(reason)}")
        {:error, :compile_error, "Test execution crashed"}

      nil ->
        {:error, :timeout}
    end
  end

  defp run_in_process(test_code, handler) do
    with {:ok, handler_modules} <- compile_handler(handler) do
      try do
        run_tests(test_code)
      after
        purge_modules(handler_modules)
      end
    end
  end

  defp compile_handler(nil), do: {:ok, []}

  defp compile_handler(code) do
    {result, diagnostics} =
      Code.with_diagnostics(fn ->
        try do
          {:ok, code |> compile() |> Enum.map(&elem(&1, 0))}
        rescue
          error -> {:error, Exception.message(error)}
        end
      end)

    with {:error, message} <- result do
      errors = for %{severity: :error, message: text} <- diagnostics, do: text
      errors = if errors == [], do: [message], else: errors
      {:error, :compile_error, "The code of the API: " <> Enum.join(errors, "\n")}
    end
  end

  defp run_tests(test_code) do
    # Prevent auto-registration with ExUnit
    compiled_modules = test_code |> deregister_exunit() |> compile()
    module_names = Enum.map(compiled_modules, fn {mod, _binary} -> mod end)

    all_test_fns =
      Enum.flat_map(module_names, fn mod ->
        for {name, fun_name} <- sandbox_tests(mod), do: {mod, name, fun_name}
      end)

    if all_test_fns == [] do
      purge_modules(module_names)
      {:error, :compile_error, "No test functions found in compiled code"}
    else
      results = Enum.map(all_test_fns, &run_single_test/1)
      purge_modules(module_names)
      {:ok, results}
    end
  rescue
    e in CompileError ->
      {:error, :compile_error, Exception.message(e)}

    e ->
      Logger.warning("Test runner error: #{Exception.message(e)}")
      {:error, :compile_error, truncate_message(Exception.message(e))}
  end

  defp compile(code) do
    case UserCode.parse(code) do
      {:ok, ast} -> ast |> ASTHardener.harden() |> UserCode.compile()
      {:error, message} -> raise ArgumentError, message
    end
  end

  defp purge_modules(module_names) do
    for mod <- module_names do
      :code.purge(mod)
      :code.delete(mod)
    end
  end

  defp deregister_exunit(code) do
    code
    |> String.replace(
      ~r/use ExUnit\.Case\b[^\n]*/,
      "use Blackboex.Testing.SandboxCase"
    )
  end

  # Helper modules in the test code have no tests
  defp sandbox_tests(mod) do
    if function_exported?(mod, :__sandbox_tests__, 0), do: mod.__sandbox_tests__(), else: []
  end

  defp run_single_test({mod, name, fun_name}) do
    start_time = System.monotonic_time(:microsecond)
    HandlerRuntime.put_all(%{})
    HandlerTables.put_project(nil)

    {status, error} =
      try do
        apply(mod, fun_name, [%{}])
        {"passed", nil}
      rescue
        e in ExUnit.AssertionError ->
          msg = format_assertion_error(e)
          {"failed", msg}

        e ->
          {"failed", truncate_message(Exception.message(e))}
      end

    elapsed = System.monotonic_time(:microsecond) - start_time

    %{
      name: name,
      status: status,
      duration_ms: div(elapsed, 1000),
      error: error
    }
  end

  defp format_assertion_error(%ExUnit.AssertionError{} = err) do
    parts = []
    parts = if err.message != "Assertion failed", do: [err.message | parts], else: parts
    parts = if err.left, do: ["Expected: #{inspect(err.left)}" | parts], else: parts
    parts = if err.right, do: ["Got: #{inspect(err.right)}" | parts], else: parts
    Enum.reverse(parts) |> Enum.join("\n") |> truncate_message()
  end

  defp truncate_message(msg) when byte_size(msg) > @max_error_length do
    String.slice(msg, 0, @max_error_length) <> "..."
  end

  defp truncate_message(msg), do: msg
end
