defmodule Blackboex.Agent.Pipeline.Generation do
  @moduledoc """
  The steps of the API agent in which the model writes: the plan of the files, each file, the tests
  and the docs.

  The model writes only the files that the request needs. The others stay as they are, and it sees
  them.
  """

  alias Blackboex.Agent.Pipeline.Budget
  alias Blackboex.Apis.Api
  alias Blackboex.Docs.DocGenerator
  alias Blackboex.LLM.Block
  alias Blackboex.LLM.Prompts
  alias Blackboex.Testing.TestGenerator

  @handler "/src/handler.ex"
  @test_file "/test/handler_test.ex"
  @path ~r"^/src/([a-z][a-z0-9_]*/)*[a-z][a-z0-9_]*\.ex$"

  @type file :: %{path: String.t(), content: String.t(), file_type: String.t()}
  @type planned :: %{path: String.t(), description: String.t()}

  @typedoc """
  What every step of a run needs. `:request` has what the person wants and the current files, and
  `:ready` takes code that compiles, with its tests when there are some.
  """
  @type context :: %{
          api: Api.t(),
          llm: Budget.llm_ctx(),
          broadcast: (term() -> term()),
          touch: (-> term()),
          request: String.t(),
          source: [file()],
          tests: [file()],
          ready: ([file()], [file()] -> term())
        }

  # ── Plan ───────────────────────────────────────────────────────

  @doc "Which files the model must write. None, when only the tests have to change."
  @spec plan(context()) :: {:ok, [planned()]} | {:error, String.t()}
  def plan(ctx) do
    start(ctx, :planning_files)
    system = Prompts.planning_prompt(template(ctx.api))
    new? = not Enum.any?(ctx.source, &(&1.path == @handler))

    with {:ok, files} <- step(ctx, :planning_files, ctx.request, system, &read_plan(&1, new?)) do
      Budget.log_step(:plan_files, :pass, "Planned #{length(files)} files")
      manifest = Enum.map(files, &%{"path" => &1.path, "description" => &1.description})
      ctx.broadcast.({:step_completed, %{step: :planning_files, manifest: manifest}})
      # The handler uses the others, and they need to know how
      {:ok, Enum.sort_by(files, &(&1.path != @handler))}
    end
  end

  defp read_plan(answer, new?) do
    json =
      case Block.extract(answer, open: [{"`", ["json", ""]}]) do
        {:ok, json} -> json
        {:error, _no_block} -> answer
      end

    with {:ok, %{"files" => files}} when is_list(files) <- Jason.decode(json),
         {:ok, files} <- planned(files) do
      paths = Enum.map(files, & &1.path)

      cond do
        new? and @handler not in paths -> {:error, "The plan must have #{@handler}."}
        paths != Enum.uniq(paths) -> {:error, "A file is in the plan more than once."}
        true -> {:ok, files}
      end
    else
      {:error, %Jason.DecodeError{} = error} ->
        {:error, "The plan is not valid JSON: #{Exception.message(error)}"}

      {:error, problem} ->
        {:error, problem}

      {:ok, _other} ->
        {:error, ~s(The plan must be {"files": [{"path": "...", "description": "..."}]}.)}
    end
  end

  defp planned(files) do
    planned =
      for %{"path" => path} = file when is_binary(path) <- files, path =~ @path do
        description = file["description"]
        %{path: path, description: if(is_binary(description), do: description, else: "")}
      end

    if length(planned) == length(files),
      do: {:ok, planned},
      else: {:error, "Each file needs a path such as /src/prices.ex. Tests are not in the plan."}
  end

  # ── Files ──────────────────────────────────────────────────────

  @doc "Writes the planned files, one at a time, and returns all the source files."
  @spec write(context(), [planned()]) :: {:ok, [file()]} | {:error, String.t()}
  def write(ctx, planned) do
    Enum.reduce_while(planned, {:ok, ctx.source}, fn file, {:ok, files} ->
      written = Enum.filter(files, &(&1 not in ctx.source))

      case write_file(ctx, file, planned, written) do
        {:ok, code} -> {:cont, {:ok, put(files, file.path, code)}}
        error -> {:halt, error}
      end
    end)
  end

  defp write_file(ctx, %{path: path} = file, planned, written) do
    step = if path == @handler, do: :generating_code, else: :generating_helpers
    start(ctx, step)
    ctx.broadcast.({:file_started, %{path: path}})

    system = Prompts.file_system_prompt(template(ctx.api))
    kept = ctx.source |> Enum.map(& &1.path) |> Kernel.--(Enum.map(planned, & &1.path))
    exists? = Enum.any?(ctx.source, &(&1.path == path))
    prompt = Prompts.file_prompt(ctx.request, file, exists?, planned, kept, written)

    with {:ok, code} <- step(ctx, step, prompt, system, &Budget.read_code/1) do
      Budget.log_step(step, :pass, "Wrote #{path}: #{String.length(code)} characters")
      ctx.broadcast.({:file_completed, %{path: path}})
      result = if step == :generating_code, do: %{step: step, code: code}, else: %{step: step}
      ctx.broadcast.({:step_completed, result})
      {:ok, code}
    end
  end

  defp put(files, path, code) do
    file = %{path: path, content: code, file_type: "source"}

    case Enum.find_index(files, &(&1.path == path)) do
      nil when path == @handler -> [file | files]
      nil -> files ++ [file]
      index -> List.replace_at(files, index, file)
    end
  end

  # ── Tests and docs ─────────────────────────────────────────────

  @doc "Writes the tests of the handler again. The other test files stay."
  @spec write_tests(context(), [file()]) :: {:ok, [file()]} | {:error, String.t()}
  def write_tests(ctx, source) do
    start(ctx, :generating_tests)
    {current, others} = Enum.split_with(ctx.tests, &(&1.path == @test_file))

    options =
      generator_options(ctx,
        source_files: source,
        current_tests: Enum.map_join(current, "\n\n", & &1.content)
      )

    case TestGenerator.generate(ctx.api, options) do
      {:ok, code} ->
        ctx.broadcast.({:step_completed, %{step: :generating_tests, test_code: code}})
        {:ok, [%{path: @test_file, content: code, file_type: "test"} | others]}

      {:error, reason} ->
        failed(ctx, :generating_tests, reason)
    end
  end

  @doc "Writes the docs. Code that works does not wait for them, so a failure gives `nil`."
  @spec write_docs(context(), [file()]) :: String.t() | nil
  def write_docs(ctx, source) do
    start(ctx, :generating_docs)
    code = Enum.map_join(source, "\n\n", &"# #{&1.path}\n#{&1.content}")

    {docs, content} =
      case DocGenerator.generate(ctx.api, generator_options(ctx, source_code: code)) do
        {:ok, docs} -> {docs, docs}
        {:error, reason} -> {nil, "There are no new docs. #{reason}"}
      end

    ctx.broadcast.(
      {:step_completed, %{step: :generating_docs, success: docs != nil, content: content}}
    )

    docs
  end

  defp generator_options(%{llm: {client, llm_opts}}, options),
    do: [client: client, token_callback: Budget.token_callback()] ++ options ++ llm_opts

  # ── Shared ─────────────────────────────────────────────────────

  defp step(ctx, step, prompt, system, read) do
    with {:error, reason} <- Budget.ask(ctx.llm, prompt, system, read),
         do: failed(ctx, step, reason)
  end

  defp failed(ctx, step, reason) do
    Budget.log_step(step, :fail, reason)
    ctx.broadcast.({:step_failed, %{step: step, error: reason}})
    {:error, reason}
  end

  defp start(ctx, step) do
    ctx.broadcast.({:step_started, %{step: step}})
    ctx.touch.()
  end

  defp template(%Api{template_type: "crud"}), do: :crud
  defp template(%Api{template_type: "webhook"}), do: :webhook
  defp template(%Api{}), do: :computation
end
