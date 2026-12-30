defmodule Blackboex.Agent.CodePipeline do
  @moduledoc """
  Changes the code of an API with few LLM calls.

  The LLM only writes: the plan of the files, the code, the tests, the docs and the fixes.
  Elixir does the rest (format, compile, lint, run the tests), so there is no agent loop.

  1. Plan the files
  2. Write the handler and the helpers, one file at a time
  3. Format, compile and lint them together (`Validation`), and ask for fixes
  4. Write the tests, run them, and ask for fixes of the tests or of the code
  5. Write the docs

  Code that compiles is never thrown away: when the tests do not pass, or the calls of the run
  end, the result comes with `partial: true`.
  """

  require Logger

  alias Blackboex.Agent.Pipeline.Budget
  alias Blackboex.Agent.Pipeline.Generation
  alias Blackboex.Agent.Pipeline.Validation
  alias Blackboex.Apis.Api
  alias Blackboex.LLM.Config
  alias Blackboex.LLM.Prompts
  alias Blackboex.LLM.PromptSanitizer
  alias Blackboex.LLM.Templates
  alias Blackboex.Tables

  @max_total_llm_calls 15
  @max_change_instruction_chars 10_000
  @max_current_file_chars 12_000
  @max_current_path_chars 200

  @type broadcast_fn :: (term() -> :ok)
  @type pipeline_opts :: [
          broadcast_fn: broadcast_fn(),
          run_id: String.t(),
          conversation_id: String.t(),
          user_id: term(),
          token_callback: (String.t() -> :ok) | nil,
          max_llm_calls: pos_integer() | nil
        ]

  @type file_entry :: %{path: String.t(), content: String.t(), file_type: String.t()}

  @type pipeline_result ::
          {:ok,
           %{
             code: String.t(),
             test_code: String.t(),
             files: [file_entry()],
             test_files: [file_entry()],
             documentation_md: String.t(),
             summary: String.t(),
             usage: map()
           }}
          | {:error, String.t() | atom()}

  @doc "Plans, writes, checks and tests the files that answer `instruction`."
  @spec run(Api.t(), String.t(), [file_entry()], [file_entry()], pipeline_opts()) ::
          pipeline_result()
  def run(api, instruction, current_files, current_test_files, opts \\ []) do
    broadcast = opts[:broadcast_fn] || fn _ -> :ok end
    run_id = opts[:run_id]
    Budget.reset_counters()
    Process.put(:pipeline_max_llm_calls, opts[:max_llm_calls] || @max_total_llm_calls)
    Process.put(:pipeline_broadcast, broadcast)
    Process.put(:token_callback, opts[:token_callback])

    request = build_change_request(instruction, current_files, current_test_files)

    with {:ok, llm_ctx} <- resolve_llm_ctx(api, opts),
         {:ok, source_files} <- write_source(api, request, llm_ctx, broadcast, run_id, opts),
         {:ok, source_files} <-
           without_streaming(fn ->
             Validation.step_validate_and_fix_files(api, source_files, llm_ctx, broadcast, run_id)
           end),
         :ok <- Budget.save_partial(source_files),
         {:ok, test_files} <-
           Generation.step_generate_test_files(api, source_files, llm_ctx, broadcast, run_id) do
      finalize(api, source_files, test_files, llm_ctx, broadcast, run_id)
    else
      {:error, :budget_exhausted} -> Budget.build_partial_result()
      {:error, _reason} = error -> error
    end
  end

  defp write_source(api, request, llm_ctx, broadcast, run_id, opts) do
    with {:ok, manifest} <- step_plan_files(api, request, llm_ctx, broadcast, run_id),
         :ok <- Budget.set_dynamic_budget(manifest, opts),
         {:ok, handler} <-
           Generation.step_generate_handler(api, request, manifest, llm_ctx, broadcast, run_id),
         :ok <- Budget.save_partial(Generation.build_source_files(handler, [])),
         {:ok, helpers} <-
           Generation.step_generate_helpers(
             api,
             request,
             handler,
             manifest,
             llm_ctx,
             broadcast,
             run_id
           ) do
      source_files = Generation.build_source_files(handler, helpers)
      Budget.save_partial(source_files)
      {:ok, source_files}
    end
  end

  # The code already compiles: tests that do not pass make a partial result, not an error.
  defp finalize(api, source_files, test_files, llm_ctx, broadcast, run_id) do
    {outcome, source_files, test_files} =
      case without_streaming(fn ->
             Validation.step_run_and_fix_test_files(
               api,
               source_files,
               test_files,
               llm_ctx,
               broadcast,
               run_id
             )
           end) do
        {:ok, fixed_source, fixed_tests} -> {passed_outcome(), fixed_source, fixed_tests}
        {:error, _reason} -> {failed_outcome(), source_files, test_files}
      end

    handler_code = Generation.get_handler_content(source_files)

    {:ok, documentation} =
      Generation.step_generate_docs(api, handler_code, llm_ctx, broadcast, run_id)

    broadcast.({:step_completed, %{step: :submitting}})

    {:ok,
     Map.merge(outcome, %{
       code: handler_code,
       test_code: Enum.map_join(test_files, "\n\n", & &1.content),
       files: source_files,
       test_files: test_files,
       documentation_md: documentation,
       usage: Budget.get_accumulated_usage()
     })}
  end

  defp passed_outcome, do: %{summary: "The API was updated and its tests pass"}

  # A plain flag: the text of the failures is in the validation report
  defp failed_outcome do
    %{
      summary: "Code generated; tests did not fully pass — review required",
      partial: true,
      tests_passed: false
    }
  end

  # The fixes must not appear in the editor as text that is being written
  defp without_streaming(fun) do
    callback = Process.get(:token_callback)
    Budget.disable_streaming()
    result = fun.()
    Budget.restore_streaming(callback)
    result
  end

  @spec build_change_request(String.t(), [file_entry()], [file_entry()]) :: String.t()
  defp build_change_request(instruction, [], []) do
    PromptSanitizer.sanitize(instruction, max_chars: @max_change_instruction_chars)
  end

  defp build_change_request(instruction, current_files, current_test_files) do
    safe_instruction =
      PromptSanitizer.sanitize(instruction, max_chars: @max_change_instruction_chars)

    current_context = format_current_files(current_files ++ current_test_files)

    """
    ## User Request
    #{safe_instruction}

    ## Current API Files
    These files are context for the change. Rewrite scaffold, obsolete code, and tests
    as needed to satisfy the user request. Do not preserve the existing structure unless
    it is still the best implementation.

    #{current_context}
    """
  end

  @spec format_current_files([file_entry()]) :: String.t()
  defp format_current_files(files) do
    files
    |> Enum.map_join("\n", fn file ->
      safe_path = PromptSanitizer.sanitize(file.path, max_chars: @max_current_path_chars)
      file_type = PromptSanitizer.sanitize(file.file_type, max_chars: 40)

      safe_content =
        file.content
        |> to_string()
        |> PromptSanitizer.sanitize(max_chars: @max_current_file_chars)

      """
      ### #{safe_path} (#{file_type})
      ```elixir
      #{safe_content}
      ```
      """
    end)
  end

  # ── LLM context resolution ──────────────────────────────────────

  # Resolves the active LLM integration of the project into `{client, llm_opts}`
  # that is threaded explicitly through each step function. There is no
  # platform fallback: APIs whose project has no integration (or APIs without
  # a project_id) propagate `{:error, :not_configured}` to the caller.
  @spec resolve_llm_ctx(Api.t(), keyword()) ::
          {:ok, Budget.llm_ctx()} | {:error, :not_configured}
  defp resolve_llm_ctx(%Api{project_id: project_id} = api, opts) when is_binary(project_id) do
    case Config.client_for_project(project_id) do
      {:ok, client, llm_opts} ->
        tables = project_id |> Tables.list() |> Tables.describe()
        call_opts = [{:project_tables, tables} | operation_metadata(api, opts)]
        {:ok, {client, Keyword.merge(llm_opts, call_opts)}}

      {:error, :not_configured} = err ->
        err
    end
  end

  defp resolve_llm_ctx(%Api{}, _opts), do: {:error, :not_configured}

  defp operation_metadata(%Api{} = api, opts) do
    [
      api_id: api.id,
      operation: "api_agent",
      organization_id: api.organization_id,
      project_id: api.project_id,
      user_id: opts[:user_id] || api.user_id
    ]
  end

  # ── Private Planning Steps ──────────────────────────────────────

  @spec step_plan_files(
          Api.t(),
          String.t(),
          Budget.llm_ctx(),
          broadcast_fn(),
          String.t() | nil
        ) ::
          {:ok, [map()]} | {:error, String.t() | atom()}
  defp step_plan_files(api, description, llm_ctx, broadcast, run_id) do
    broadcast.({:step_started, %{step: :planning_files}})
    Budget.touch_run(run_id)

    template_type = Budget.template_atom(api.template_type)

    system = """
    #{Prompts.planning_prompt(template_type)}

    #{Templates.get_multi_file_guide()}
    """

    case Budget.guarded_llm_call(llm_ctx, description, system) do
      {:ok, content} ->
        case parse_manifest(content) do
          {:ok, files} ->
            Budget.log_step("plan_files", :pass, "Planned #{length(files)} files")
            broadcast.({:step_completed, %{step: :planning_files, manifest: files}})
            {:ok, files}

          {:error, reason} ->
            Budget.log_step("plan_files", :fail, "Invalid manifest: #{reason}")
            fallback = default_manifest()
            broadcast.({:step_completed, %{step: :planning_files, manifest: fallback}})
            {:ok, fallback}
        end

      {:error, reason} ->
        Budget.log_step("plan_files", :fail, inspect(reason))
        fallback = default_manifest()
        broadcast.({:step_completed, %{step: :planning_files, manifest: fallback}})
        {:ok, fallback}
    end
  end

  @spec default_manifest() :: [map()]
  defp default_manifest do
    [
      %{"path" => "/src/handler.ex", "description" => "Main handler", "role" => "handler"},
      %{
        "path" => "/src/request_schema.ex",
        "description" => "Request schema with validation",
        "role" => "helper"
      },
      %{
        "path" => "/src/response_schema.ex",
        "description" => "Response schema",
        "role" => "helper"
      },
      %{"path" => "/src/helpers.ex", "description" => "Helper functions", "role" => "helper"}
    ]
  end

  @spec parse_manifest(String.t()) :: {:ok, [map()]} | {:error, String.t()}
  defp parse_manifest(content) do
    # Extract JSON from response (may be wrapped in ```json blocks)
    json_str =
      case Regex.run(~r/```(?:json)?\s*\n(.*?)```/s, content) do
        [_, json] -> String.trim(json)
        nil -> String.trim(content)
      end

    case Jason.decode(json_str) do
      {:ok, %{"files" => files}} when is_list(files) ->
        handler_count = Enum.count(files, &(&1["role"] == "handler"))

        cond do
          handler_count == 0 ->
            {:error, "No handler file in manifest"}

          handler_count > 1 ->
            {:error, "Multiple handler files in manifest"}

          true ->
            {:ok, ensure_minimum_files(files)}
        end

      {:ok, _} ->
        {:error, "Invalid manifest structure"}

      {:error, reason} ->
        Logger.warning("Agent manifest JSON parse failed: #{inspect(reason)}")
        {:error, "Invalid manifest JSON returned by the model."}
    end
  end

  # Ensure manifest has at least the 4 required files
  @spec ensure_minimum_files([map()]) :: [map()]
  defp ensure_minimum_files(files) do
    existing_paths = MapSet.new(files, & &1["path"])

    required = [
      %{
        "path" => "/src/request_schema.ex",
        "description" => "Request schema with validation",
        "role" => "helper"
      },
      %{
        "path" => "/src/response_schema.ex",
        "description" => "Response schema",
        "role" => "helper"
      },
      %{"path" => "/src/helpers.ex", "description" => "Helper functions", "role" => "helper"}
    ]

    missing = Enum.reject(required, &MapSet.member?(existing_paths, &1["path"]))
    files ++ missing
  end
end
