defmodule Blackboex.Agent.CodePipeline do
  @moduledoc """
  Deterministic pipeline that orchestrates code generation with minimal LLM calls.

  Instead of running an LLM agent loop where the model decides each step
  (8-10 LLM calls), this pipeline calls the LLM only for creative tasks
  (generate code, fix errors) and runs mechanical steps directly in Elixir
  (format, compile, lint, run tests). Result: 2-4 LLM calls per generation.

  ## Pipeline Steps

  1. LLM generates code (streaming)
  2. Elixir formats code (Linter.auto_format)
  3. Elixir compiles code (Compiler.compile) — LLM fixes if errors (max 2 retries)
  4. Elixir lints code (Linter.run_all) — LLM fixes if issues (max 2 retries)
  5. LLM generates tests (TestGenerator)
  6. Elixir runs tests (TestRunner) — LLM fixes if failures (max 2 retries)
  7. Returns code + test_code + summary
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
  alias Blackboex.Organizations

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

  # ── Public API ──────────────────────────────────────────────────

  @spec run_generation(Api.t(), String.t(), pipeline_opts()) :: pipeline_result()
  def run_generation(api, description, opts \\ []) do
    broadcast = opts[:broadcast_fn] || fn _ -> :ok end
    run_id = opts[:run_id]
    Budget.reset_counters()
    max_calls = opts[:max_llm_calls] || @max_total_llm_calls
    Process.put(:pipeline_max_llm_calls, max_calls)
    Process.put(:pipeline_run_id, run_id)
    Process.put(:token_callback, opts[:token_callback])

    with {:ok, llm_ctx} <- resolve_llm_ctx(api, opts),
         {:ok, code} <-
           Generation.step_generate_code(api, description, llm_ctx, broadcast, run_id),
         {:ok, code} <- Validation.step_validate_and_fix(api, code, llm_ctx, broadcast, run_id),
         {:ok, test_code} <-
           Generation.step_generate_tests(api, code, llm_ctx, broadcast, run_id) do
      finalize_single_file(api, code, test_code, llm_ctx, broadcast, run_id)
    end
  end

  # Tests are a NON-FATAL gate. A handler that compiles and lints is shippable;
  # if its tests can't be made to pass, we keep the code AND the failing tests
  # and return a PARTIAL result (status :partial → a reviewable proposal is still
  # created) instead of discarding the whole generation. The user decides whether
  # to accept. This replaces the old "delete failing tests to go green" behavior:
  # failures are surfaced, never hidden.
  @spec finalize_single_file(
          Api.t(),
          String.t(),
          String.t(),
          term(),
          broadcast_fn(),
          String.t() | nil
        ) ::
          {:ok, map()}
  defp finalize_single_file(api, code, test_code, llm_ctx, broadcast, run_id) do
    {tests_passed?, final_tests} =
      case Validation.step_run_and_fix_tests(api, code, test_code, llm_ctx, broadcast, run_id) do
        {:ok, tc} -> {true, tc}
        {:error, _reason} -> {false, test_code}
      end

    doc_md = generate_docs_lenient(api, code, llm_ctx, broadcast, run_id)
    broadcast.({:step_completed, %{step: :submitting}})

    base = %{
      code: code,
      test_code: final_tests,
      documentation_md: doc_md,
      usage: Budget.get_accumulated_usage()
    }

    {:ok, mark_tests_outcome(base, tests_passed?, "Code generated and validated")}
  end

  # `step_generate_docs/5` is itself lenient — it returns `{:ok, ""}` when doc
  # generation is skipped/fails, never `{:error, _}` in practice — so a single
  # `{:ok, md}` match is exhaustive and keeps docs non-fatal to the pipeline.
  @spec generate_docs_lenient(Api.t(), String.t(), term(), broadcast_fn(), String.t() | nil) ::
          String.t()
  defp generate_docs_lenient(api, code, llm_ctx, broadcast, run_id) do
    {:ok, md} = Generation.step_generate_docs(api, code, llm_ctx, broadcast, run_id)
    md
  end

  # Adds the partial/tests_passed markers when the test suite did not fully pass.
  # `tests_passed: false` is a plain flag — no raw failure text leaks into the
  # result (the failing tests themselves live in `test_code`; per-step detail is
  # in the validation report).
  @spec mark_tests_outcome(map(), boolean(), String.t()) :: map()
  defp mark_tests_outcome(base, true, success_summary),
    do: Map.put(base, :summary, success_summary)

  defp mark_tests_outcome(base, false, _success_summary) do
    base
    |> Map.put(:summary, "Code generated; tests did not fully pass — review required")
    |> Map.put(:partial, true)
    |> Map.put(:tests_passed, false)
  end

  # Multi-file counterpart of `finalize_single_file/6`: the test-run step is
  # non-fatal — preserve source + test files and ship a partial result rather
  # than discarding a validated multi-file artifact when tests can't pass.
  @spec finalize_multi_file(
          Api.t(),
          [map()],
          [map()],
          String.t(),
          term(),
          broadcast_fn(),
          String.t() | nil,
          term()
        ) :: {:ok, map()}
  defp finalize_multi_file(
         api,
         source_files,
         test_files,
         summary_action,
         llm_ctx,
         broadcast,
         run_id,
         saved_callback
       ) do
    {tests_passed?, final_test_files} =
      case Validation.step_run_and_fix_test_files(
             api,
             source_files,
             test_files,
             llm_ctx,
             broadcast,
             run_id
           ) do
        {:ok, tf} -> {true, tf}
        {:error, _reason} -> {false, test_files}
      end

    Budget.restore_streaming(saved_callback)
    handler_code = Generation.get_handler_content(source_files)
    doc_md = generate_docs_lenient(api, handler_code, llm_ctx, broadcast, run_id)
    broadcast.({:step_completed, %{step: :submitting}})

    base = %{
      code: handler_code,
      test_code: Enum.map_join(final_test_files, "\n\n", & &1.content),
      files: source_files,
      test_files: final_test_files,
      documentation_md: doc_md,
      usage: Budget.get_accumulated_usage()
    }

    {:ok,
     mark_tests_outcome(base, tests_passed?, "Multi-file API #{summary_action} and validated")}
  end

  # ── Multi-File Generation ────────────────────────────────────

  @spec run_multi_file_generation(Api.t(), String.t(), pipeline_opts()) :: pipeline_result()
  def run_multi_file_generation(api, description, opts \\ []) do
    run_multi_file_change(api, description, [], [], "generated", opts)
  end

  # ── Multi-File Edit ────────────────────────────────────────────

  @spec run_multi_file_edit(Api.t(), String.t(), [file_entry()], [file_entry()], pipeline_opts()) ::
          pipeline_result()
  def run_multi_file_edit(api, instruction, current_files, current_test_files, opts \\ []) do
    run_multi_file_change(api, instruction, current_files, current_test_files, "updated", opts)
  end

  defp run_multi_file_change(
         api,
         instruction,
         current_files,
         current_test_files,
         summary_action,
         opts
       ) do
    broadcast = opts[:broadcast_fn] || fn _ -> :ok end
    run_id = opts[:run_id]
    Budget.reset_counters()
    max_calls = opts[:max_llm_calls] || @max_total_llm_calls
    Process.put(:pipeline_max_llm_calls, max_calls)
    Process.put(:pipeline_run_id, run_id)
    Process.put(:token_callback, opts[:token_callback])
    saved_callback = Process.get(:token_callback)
    change_request = build_change_request(instruction, current_files, current_test_files)

    result =
      with {:ok, llm_ctx} <- resolve_llm_ctx(api, opts),
           {:ok, manifest} <- step_plan_files(api, change_request, llm_ctx, broadcast, run_id),
           :ok <- Budget.set_dynamic_budget(manifest, opts),
           {:ok, handler_code} <-
             Generation.step_generate_handler(
               api,
               change_request,
               manifest,
               llm_ctx,
               broadcast,
               run_id
             ),
           :ok <- Budget.save_partial(:handler, handler_code),
           {:ok, helper_files} <-
             Generation.step_generate_helpers(
               api,
               change_request,
               handler_code,
               manifest,
               llm_ctx,
               broadcast,
               run_id
             ),
           source_files <- Generation.build_source_files(handler_code, helper_files),
           :ok <- Budget.save_partial(:source_files, source_files),
           # Disable streaming for validation/fix phases — fixes must not appear in editor.
           :ok <- Budget.disable_streaming(),
           {:ok, source_files} <-
             Validation.step_validate_and_fix_files(
               api,
               source_files,
               llm_ctx,
               broadcast,
               run_id
             ),
           :ok <- Budget.save_partial(:source_files, source_files),
           # Re-enable streaming for test generation.
           :ok <- Budget.restore_streaming(saved_callback),
           {:ok, test_files} <-
             Generation.step_generate_test_files(
               api,
               source_files,
               llm_ctx,
               broadcast,
               run_id
             ),
           # Disable streaming for the test fix phase.
           :ok <- Budget.disable_streaming() do
        finalize_multi_file(
          api,
          source_files,
          test_files,
          summary_action,
          llm_ctx,
          broadcast,
          run_id,
          saved_callback
        )
      end

    case result do
      {:error, :budget_exhausted} -> Budget.build_partial_result()
      other -> other
    end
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
    |> Enum.map(fn file ->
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
    |> Enum.join("\n")
  end

  @spec run_edit(Api.t(), String.t(), String.t(), String.t(), pipeline_opts()) ::
          pipeline_result()
  def run_edit(api, instruction, current_code, current_tests, opts \\ []) do
    broadcast = opts[:broadcast_fn] || fn _ -> :ok end
    run_id = opts[:run_id]
    Budget.reset_counters()
    max_calls = opts[:max_llm_calls] || @max_total_llm_calls
    Process.put(:pipeline_max_llm_calls, max_calls)
    Process.put(:pipeline_run_id, run_id)
    Process.put(:token_callback, opts[:token_callback])

    with {:ok, llm_ctx} <- resolve_llm_ctx(api, opts),
         {:ok, code} <-
           Generation.step_edit_code(
             api,
             instruction,
             current_code,
             current_tests,
             llm_ctx,
             broadcast,
             run_id
           ),
         {:ok, code} <- Validation.step_validate_and_fix(api, code, llm_ctx, broadcast, run_id),
         {:ok, test_code} <-
           Generation.step_edit_tests(
             api,
             code,
             instruction,
             current_tests,
             llm_ctx,
             broadcast,
             run_id
           ),
         {:ok, test_code} <-
           Validation.step_run_and_fix_tests(api, code, test_code, llm_ctx, broadcast, run_id),
         {:ok, doc_md} <-
           Generation.step_generate_docs(api, code, llm_ctx, broadcast, run_id) do
      broadcast.({:step_completed, %{step: :submitting}})

      {:ok,
       %{
         code: code,
         test_code: test_code,
         documentation_md: doc_md,
         summary: "Code updated and validated",
         usage: Budget.get_accumulated_usage()
       }}
    end
  end

  # ── LLM context resolution ──────────────────────────────────────

  # Resolves the project-scoped Anthropic key into `{client, llm_opts}`
  # that is threaded explicitly through each step function. There is no
  # platform fallback: APIs whose project has no key (or APIs without
  # a project_id) propagate `{:error, :not_configured}` to the caller.
  @spec resolve_llm_ctx(Api.t(), keyword()) ::
          {:ok, Budget.llm_ctx()} | {:error, :not_configured}
  defp resolve_llm_ctx(%Api{project_id: project_id} = api, opts) when is_binary(project_id) do
    case Config.client_for_project(project_id) do
      {:ok, client, llm_opts} ->
        {:ok, {client, Keyword.merge(llm_opts, operation_metadata(api, opts))}}

      {:error, :not_configured} = err ->
        err
    end
  end

  defp resolve_llm_ctx(%Api{}, _opts), do: {:error, :not_configured}

  defp operation_metadata(%Api{} = api, opts) do
    [
      api_id: api.id,
      model: Config.default_provider().model,
      operation: "api_agent",
      organization_id: api.organization_id,
      plan: organization_plan(api.organization_id),
      project_id: api.project_id,
      provider: Config.default_provider().name,
      user_id: opts[:user_id] || api.user_id
    ]
  end

  defp organization_plan(nil), do: :free

  defp organization_plan(organization_id) do
    case Organizations.get_organization(organization_id) do
      %{plan: plan} when is_atom(plan) -> plan
      _organization -> :free
    end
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
