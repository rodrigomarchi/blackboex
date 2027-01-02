defmodule Blackboex.Playgrounds.Executor do
  @moduledoc """
  Executes playground code in a sandboxed environment.

  `Blackboex.CodeGen.ASTValidator` checks the code against the list of modules below,
  which adds `IO` and the playground helpers to what API handlers can use.

  Evaluates the pre-validated AST via `Code.eval_quoted/2` inside a
  process-isolated sandbox with heap and timeout limits.

  Reuses the existing `SandboxTaskSupervisor` from the application supervision tree.
  """

  alias Blackboex.CodeGen.ASTValidator
  alias Blackboex.CodeGen.HandlerTables
  alias Blackboex.CodeGen.UserCode
  alias Blackboex.FlowExecutor.EnvResolver
  alias Blackboex.Playgrounds.CompileCheck

  @max_heap_size 10_485_760
  @timeout 15_000
  @max_output_length 65_536

  # Allowlist of safe modules for playground use
  @allowed_modules ~w(
    Enum Map List String Integer Float Tuple Keyword MapSet
    Date Time DateTime NaiveDateTime Calendar Regex URI Base
    Decimal Jason Access Stream Range Atom IO Kernel Bitwise Exception
    Blackboex.Playgrounds.Http Blackboex.Playgrounds.Api
  )

  # What reaches something out of the code
  @outside ~w(Blackboex.Playgrounds.Http Blackboex.Playgrounds.Api)

  # Names the code of the person in a stack trace
  @file_name "playground"
  @rate_limit_window 60_000
  @rate_limit_max 10

  @spec allowed_modules() :: [String.t()]
  def allowed_modules, do: @allowed_modules

  @doc "Whether the code can run here, and calls only functions that exist. It does not run it."
  @spec check(String.t()) :: :ok | {:error, String.t()}
  def check(source_code), do: with({:ok, _ast} <- validate(source_code, :all), do: :ok)

  @doc """
  Runs code that nobody saw yet, only when it reaches nothing outside: no address, flow, API, table or
  env var. The rest is `:outside`, and does not run.
  """
  @spec rehearse(String.t()) :: :ok | :outside | {:error, String.t()}
  def rehearse(source_code) do
    options = [allowed_modules: @allowed_modules -- @outside, defmodule: false]

    with {:ok, ast} <- ASTValidator.validate(source_code, options),
         false <- data?(ast),
         {:ok, _printed} <- run_sandboxed(ast, %{}, nil) do
      :ok
    else
      {:error, [_ | _]} -> :outside
      true -> :outside
      {:error, message} -> {:error, message}
    end
  end

  # The data of the project
  defp data?(ast) do
    names = [:env | Keyword.keys(HandlerTables.functions())]

    {_ast, found?} =
      Macro.prewalk(ast, false, fn
        {name, _meta, _args} = node, found? when is_atom(name) -> {node, found? or name in names}
        node, found? -> {node, found?}
      end)

    found?
  end

  @spec execute(String.t()) :: {:ok, String.t()} | {:error, String.t()}
  def execute(source_code) when is_binary(source_code) do
    with {:ok, ast} <- validate(source_code, :errors) do
      run_sandboxed(ast, %{}, nil)
    end
  end

  @spec execute(String.t(), integer() | String.t()) :: {:ok, String.t()} | {:error, String.t()}
  def execute(source_code, user_id) when is_binary(source_code) do
    execute(source_code, user_id, nil)
  end

  @doc """
  Runs playground code with an explicit `project_id`. The project's env vars
  are loaded via `Blackboex.ProjectEnvVars.load_runtime_map/1` and exposed to
  user code as the `env` binding (a `%{String.t() => String.t()}` map).
  """
  @spec execute(String.t(), integer() | String.t(), Ecto.UUID.t() | nil) ::
          {:ok, String.t()} | {:error, String.t()}
  def execute(source_code, user_id, project_id) when is_binary(source_code) do
    with :ok <- check_rate_limit(user_id),
         {:ok, ast} <- validate(source_code, :errors) do
      env_map = load_env_map(project_id)
      run_sandboxed(ast, env_map, project_id)
    end
  end

  defp load_env_map(nil), do: %{}

  defp load_env_map(project_id) do
    Blackboex.ProjectEnvVars.load_runtime_map(project_id)
  end

  defp check_rate_limit(user_id) do
    bucket = "playground_exec:#{user_id}"

    case ExRated.check_rate(bucket, @rate_limit_window, @rate_limit_max) do
      {:ok, _count} ->
        :ok

      {:error, _limit} ->
        {:error, "Rate limit exceeded: max #{@rate_limit_max} executions per minute"}
    end
  end

  defp validate(source_code, problems) do
    options = [allowed_modules: @allowed_modules, defmodule: false]

    with {:ok, ast} <- ASTValidator.validate(source_code, options),
         [] <- ast |> with_tables() |> CompileCheck.problems(source_code, problems) do
      {:ok, with_tables(ast)}
    else
      {:error, reasons} -> {:error, Enum.join(reasons, "; ")}
      [_ | _] = problems -> {:error, Enum.join(problems, "\n")}
    end
  end

  # `table_find` and the others, as in the code of an API
  defp with_tables(ast) do
    quote do
      import HandlerTables, only: unquote(HandlerTables.functions()), warn: false
      unquote(ast)
    end
  end

  defp run_sandboxed(ast, env_map, project_id) do
    # It lives out of the task, so what the code printed stays when the task dies
    {:ok, printed} = StringIO.open("")
    result = ast |> run_task(env_map, project_id, printed) |> await()
    {:ok, {_input, text}} = StringIO.close(printed)

    {status, text} = output(result, String.trim_trailing(text))
    # The output is saved, and people and the AI read it
    {status, text |> EnvResolver.redact_text(env_map) |> cut()}
  end

  defp run_task(ast, env_map, project_id, printed) do
    Task.Supervisor.async_nolink(Blackboex.SandboxTaskSupervisor, fn ->
      Process.flag(:max_heap_size, %{size: @max_heap_size, kill: true, error_logger: false})
      Process.put(:playground_project_id, project_id)
      HandlerTables.put_project(project_id)
      Process.group_leader(self(), printed)

      try do
        {:ok, UserCode.eval(ast, [env: env_map], %{__ENV__ | file: @file_name})}
      rescue
        e -> {:error, String.trim(Exception.message(e)) <> line(__STACKTRACE__)}
      catch
        kind, reason -> {:error, "#{kind}: #{inspect(reason)}" <> line(__STACKTRACE__)}
      end
    end)
  end

  defp await(task) do
    timeout = timeout_ms()

    case Task.yield(task, timeout) || Task.shutdown(task) do
      {:ok, result} ->
        result

      {:exit, {:killed, _}} ->
        {:error, "Execution killed: memory limit exceeded"}

      {:exit, reason} ->
        {:error, "Execution failed: #{inspect(reason)}"}

      nil ->
        {:error, "Stopped after #{Blackboex.Duration.words(timeout)}, the time limit"}
    end
  end

  # `IO.puts` and `Enum.each` at the end give `:ok`, which says nothing to who reads the output
  defp output({:ok, :ok}, printed) when printed != "", do: {:ok, printed}

  defp output({:ok, value}, printed) do
    value = inspect(value, pretty: true, limit: 1000)
    {:ok, if(printed == "", do: value, else: "#{printed}\n#{value}")}
  end

  defp output({:error, message}, ""), do: {:error, message}

  defp output({:error, message}, printed),
    do: {:error, "#{message}\n\nPrinted before the error:\n#{printed}"}

  defp cut(text), do: String.slice(text, 0, @max_output_length)

  defp line(stacktrace) do
    Enum.find_value(stacktrace, "", fn {_module, _function, _arity, location} ->
      if location[:file] == to_charlist(@file_name), do: " (line #{location[:line]})"
    end)
  end

  defp timeout_ms do
    Application.get_env(:blackboex, __MODULE__, [])
    |> Keyword.get(:timeout_ms, @timeout)
  end
end
