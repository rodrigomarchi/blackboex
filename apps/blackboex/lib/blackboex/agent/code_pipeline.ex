defmodule Blackboex.Agent.CodePipeline do
  @moduledoc """
  Changes the code of an API with few calls to the model.

  The model only writes: the plan of the files, the code, the tests, the docs and the fixes.
  Elixir does the rest (format, compile, lint, run the tests), so there is no agent loop.

  1. Plan which files must change (`Generation`)
  2. Write them, one at a time. The others stay as they are
  3. Format, compile and lint all of them together (`Validation`), and ask for fixes
  4. Write the tests, run them, and ask for fixes of the tests or of the code
  5. Write the docs

  Code that compiles is never thrown away. It goes to `:on_partial` at once, for whoever ends the
  run when something stops it later, and tests that do not pass give a result with `partial: true`.
  """

  alias Blackboex.Agent.Pipeline.Budget
  alias Blackboex.Agent.Pipeline.Generation
  alias Blackboex.Agent.Pipeline.Validation
  alias Blackboex.AgentConversations
  alias Blackboex.Agents.UserPrompt
  alias Blackboex.Apis.Api
  alias Blackboex.LLM.Config
  alias Blackboex.LLM.Prompts
  alias Blackboex.LLM.PromptSanitizer
  alias Blackboex.Tables

  @handler "/src/handler.ex"

  @typedoc """
  - `:history` - the conversation before this request
  - `:on_usage` - gets the tokens and the cost of each call
  - `:on_partial` - gets a result as soon as its code compiles, and again when it gets better
  - `:token_callback` - gets the text while the model writes it
  """
  @type option ::
          {:broadcast_fn, (term() -> term())}
          | {:run_id, Ecto.UUID.t()}
          | {:user_id, integer()}
          | {:history, [UserPrompt.turn()]}
          | {:on_usage, (map() -> term())}
          | {:on_partial, (result() -> term())}
          | {:token_callback, (String.t() -> :ok)}
          | {:max_llm_calls, pos_integer()}

  @type file :: Generation.file()
  @type result :: %{
          required(:code) => String.t(),
          required(:test_code) => String.t(),
          required(:files) => [file()],
          required(:test_files) => [file()],
          required(:documentation_md) => String.t() | nil,
          required(:summary) => String.t(),
          optional(:partial) => true
        }

  @doc "Changes the files of an API to do what `instruction` says. The error is for the person."
  @spec run(Api.t(), String.t(), [file()], [file()], [option()]) ::
          {:ok, result()} | {:error, String.t() | :not_configured}
  def run(api, instruction, current_files, current_test_files, opts \\ []) do
    Budget.start(opts)
    current = Enum.map_join(current_files ++ current_test_files, & &1.content)

    with :ok <- PromptSanitizer.check_size(current),
         {:ok, llm} <- resolve_llm(api, opts),
         ctx = context(api, llm, instruction, current_files, current_test_files, opts),
         {:ok, planned} <- Generation.plan(ctx),
         :ok <- Budget.plan_for(length(planned)),
         {:ok, source} <- Generation.write(ctx, planned),
         {:ok, source} <- Budget.quietly(fn -> Validation.compile(ctx, source) end),
         {:ok, tests} <- Generation.write_tests(ctx, source) do
      finish(ctx, Budget.quietly(fn -> Validation.run_tests(ctx, source, tests) end))
    end
  end

  defp context(api, llm, instruction, source, tests, opts) do
    on_partial = opts[:on_partial] || fn _result -> :ok end

    %{
      api: api,
      llm: llm,
      broadcast: opts[:broadcast_fn] || fn _event -> :ok end,
      touch: fn -> if opts[:run_id], do: AgentConversations.touch_run(opts[:run_id]) end,
      request: request(instruction, source ++ tests, opts[:history]),
      source: source,
      tests: tests,
      ready: fn source, tests -> on_partial.(result(source, tests, nil, "The code compiles")) end
    }
  end

  defp request(instruction, [], history), do: UserPrompt.build(instruction, history: history)

  defp request(instruction, files, history) do
    current = """
    Current files of the API. What the request does not need stays as it is:

    #{Prompts.sections(files)}

    """

    UserPrompt.build(instruction, history: history, current: current)
  end

  defp finish(ctx, {:ok, source, tests}) do
    result = finish(ctx, source, tests, "The API was updated and its tests pass")
    {:ok, result}
  end

  # The code compiles: a person can review it, and finish it
  defp finish(ctx, {:error, reason, source, tests}) do
    result = finish(ctx, source, tests, "The code compiles, but needs your review. #{reason}")
    {:ok, Map.put(result, :partial, true)}
  end

  defp finish(ctx, source, tests, summary) do
    docs = Generation.write_docs(ctx, source)
    ctx.broadcast.({:step_completed, %{step: :submitting}})
    result(source, tests, docs, summary)
  end

  defp result(source, tests, docs, summary) do
    %{
      code: Enum.find_value(source, "", &(&1.path == @handler && &1.content)),
      test_code: Enum.map_join(tests, "\n\n", & &1.content),
      files: source,
      test_files: tests,
      documentation_md: docs,
      summary: summary
    }
  end

  # There is no fallback for the whole instance: an API whose project has no integration
  # gives `:not_configured`
  defp resolve_llm(%Api{project_id: project_id} = api, opts) when is_binary(project_id) do
    with {:ok, client, llm_opts} <- Config.client_for_project(project_id) do
      call = [
        api_id: api.id,
        operation: "api_agent",
        organization_id: api.organization_id,
        project_id: project_id,
        user_id: opts[:user_id] || api.user_id,
        on_usage: opts[:on_usage],
        project_tables: project_id |> Tables.list() |> Tables.describe()
      ]

      {:ok, {client, Keyword.merge(llm_opts, call)}}
    end
  end

  defp resolve_llm(%Api{}, _opts), do: {:error, :not_configured}
end
