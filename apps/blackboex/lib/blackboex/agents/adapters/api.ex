defmodule Blackboex.Agents.Adapters.Api do
  @moduledoc """
  API family adapter for the unified `Blackboex.Agents` runtime — the most
  complex family. Reuses the existing multi-file `Agent.CodePipeline`
  (plan→generate→format→compile→lint→test→docs loop) and
  `Agent.Session.SchemaRegistration` unchanged.

  Two things make the API agent richer than the other families, both handled
  without changing the generic runtime contract:

    * **Intermediate events during the run.** The pipeline emits a step/file/tool
      event stream. `run_pipeline/3` wires it through
      `Adapters.Api.PipelineBridge`, which persists unified `AgentEvent`s
      (`tool_call`/`tool_result`, using the tool_* columns the schema already
      has) and broadcasts the rich tuples (`:agent_action`/`:tool_result`/
      `:file_*`/`:manifest_ready`/`:agent_streaming`) on the unified run topic.
    * **Multi-entity artifact.** `apply_result/2` does the multi-step persistence:
      for **generation** it upserts `ApiFile`s, updates the `Api`, and (when
      complete) creates an `ApiVersion` + registers the schema; for **edit** it
      creates an `ApiEditProposal` (NOT applied — awaits user acceptance). It
      returns a plain map of extra fields (`status`/`api_version_id`/
      `proposal_id`/`code`/`test_code`) that the generic `ChainRunner` merges into
      the run `output`, the completion columns, and the `:agent_run_completed`
      broadcast.

  generate-vs-edit is an explicit caller choice (not derived from subject state),
  so the facade passes it via `opts[:run_type]`. Failure flips
  `Api.generation_status` through the optional `on_failure/2` callback.
  """

  @behaviour Blackboex.Agents.Adapter

  require Logger

  alias Blackboex.Agent.CodePipeline
  alias Blackboex.Agent.Session.SchemaRegistration
  alias Blackboex.AgentConversations.AgentRun
  alias Blackboex.Agents.Adapters.Api.PipelineBridge
  alias Blackboex.Agents.PlanGenerator
  alias Blackboex.Apis
  alias Blackboex.Apis.Api

  @impl true
  def subject_type, do: :api

  @impl true
  def timeout_ms, do: :timer.minutes(7)

  @impl true
  def authorize(:start, %{organization: %{id: org_id}}, %Api{organization_id: org_id})
      when not is_nil(org_id),
      do: :ok

  def authorize(_action, _scope, _subject), do: {:error, :unauthorized}

  @impl true
  def load_subject(run), do: Apis.get_api(run.organization_id, run.subject_id)

  @impl true
  def build_run_args(%Api{}, _message, opts) do
    run_type = opts[:run_type] || :generation
    %{run_type: run_type, input: %{}}
  end

  @impl true
  def run_pipeline(%AgentRun{} = run, _token_sink, _opts) do
    case load_subject(run) do
      nil ->
        {:error, :api_not_found}

      %Api{} = api ->
        pipeline_opts = [
          broadcast_fn: PipelineBridge.build_broadcast_fn(run),
          token_callback: PipelineBridge.build_token_callback(run.id),
          run_id: run.id,
          conversation_id: run.conversation_id,
          user_id: run.user_id
        ]

        api
        |> run_pipeline_for(run, pipeline_opts)
        |> normalize_result()
    end
  end

  defp run_pipeline_for(api, %AgentRun{run_type: :edit} = run, opts) do
    current_files =
      api.id
      |> Apis.get_source_for_compilation()
      |> Enum.map(&%{path: &1.path, content: &1.content, file_type: "source"})

    current_test_files =
      api.id
      |> Apis.get_tests_for_running()
      |> Enum.map(&%{path: &1.path, content: &1.content, file_type: "test"})

    CodePipeline.run_multi_file_edit(
      api,
      run.trigger_message,
      current_files,
      current_test_files,
      opts
    )
  end

  defp run_pipeline_for(api, %AgentRun{} = run, opts) do
    CodePipeline.run_multi_file_generation(api, run.trigger_message, opts)
  end

  # The pipeline nests metrics under :usage; the generic runtime reads top-level
  # :input_tokens/:output_tokens/:cost_cents. Flatten them and keep :summary.
  defp normalize_result({:ok, result}) do
    usage = result[:usage] || %{}

    {:ok,
     result
     |> Map.put(:input_tokens, Map.get(usage, :input_tokens, 0) || 0)
     |> Map.put(:output_tokens, Map.get(usage, :output_tokens, 0) || 0)
     |> Map.put(:cost_cents, Map.get(usage, :cost_cents, 0) || 0)
     |> Map.put_new(:summary, result[:summary] || "Completed")}
  end

  defp normalize_result(other), do: other

  @impl true
  def apply_result(%AgentRun{} = run, result) do
    status = if Map.get(result, :partial, false), do: :partial, else: :completed

    case load_subject(run) do
      nil -> {:error, :api_not_found}
      %Api{} = api -> apply_for(run.run_type, api, run, result, status)
    end
  end

  defp apply_for(:edit, api, run, result, status) do
    files = files_from_result(result)

    if files == [] do
      _ = update_generation_status(api, status)
      {:ok, base_output(result, status)}
    else
      create_proposal(api, run, result, status, files)
    end
  end

  defp apply_for(_generation, api, run, result, status) do
    gen_status = if status == :completed, do: "completed", else: "partial"

    Apis.upsert_files(api, files_from_result(result), %{source: "generation"})

    {:ok, _api} =
      Apis.update_api(
        api,
        %{generation_status: gen_status, generation_error: nil}
        |> maybe_put(:documentation_md, result[:documentation_md])
      )

    version_id = maybe_create_version_and_schema(api, run, status)

    {:ok, base_output(result, status) |> maybe_put(:api_version_id, version_id)}
  end

  defp maybe_create_version_and_schema(api, run, :completed) do
    version_id =
      case Apis.create_version(api, %{
             source: "generation",
             prompt: run.trigger_message,
             compilation_status: "success",
             created_by_id: run.user_id
           }) do
        {:ok, version} -> version.id
        {:error, reason} -> log_and_nil("create version", run.id, reason)
      end

    SchemaRegistration.register_and_extract_schema(run.subject_id, run.organization_id)
    version_id
  end

  defp maybe_create_version_and_schema(_api, _run, _status), do: nil

  defp create_proposal(api, run, result, status, files) do
    case Apis.get_edit_proposal_by_run(api.organization_id, run.id) do
      nil -> insert_proposal(api, run, result, status, files)
      proposal -> {:ok, base_output(result, status) |> Map.put(:proposal_id, proposal.id)}
    end
  end

  defp insert_proposal(api, run, result, status, files) do
    attrs = %{
      run_id: run.id,
      created_by_id: run.user_id,
      summary: result[:summary] || run.trigger_message,
      files: files,
      api_attrs: %{} |> maybe_put(:documentation_md, result[:documentation_md]),
      validation_metadata: %{"run_status" => to_string(status)}
    }

    case Apis.create_edit_proposal(api, attrs) do
      {:ok, proposal} ->
        _ = update_generation_status(api, status)
        {:ok, base_output(result, status) |> Map.put(:proposal_id, proposal.id)}

      {:error, reason} ->
        Logger.warning("Failed to create edit proposal for run #{run.id}: #{inspect(reason)}")
        {:error, reason}
    end
  end

  @impl true
  def supports_planning?, do: true

  @impl true
  def plan_pipeline(%AgentRun{} = run, _token_sink, _opts) do
    content =
      case load_subject(run) do
        %Api{} = api -> current_source(api)
        nil -> ""
      end

    PlanGenerator.generate(run, %{
      subject_label: "HTTP API handler (Elixir, multi-file)",
      current_content: content,
      user_request: run.trigger_message
    })
  end

  defp current_source(%Api{id: api_id}) do
    api_id
    |> Apis.get_source_for_compilation()
    |> Enum.map_join("\n\n", fn file -> "# #{file.path}\n#{file.content}" end)
  end

  @impl true
  def on_failure(%AgentRun{} = run, reason) do
    case load_subject(run) do
      nil ->
        :ok

      %Api{} = api ->
        failed_report = Map.put(api.validation_report || %{}, "overall", "fail")

        Apis.update_api(api, %{
          generation_status: "failed",
          generation_error: String.slice(reason, 0, 5000),
          validation_report: failed_report
        })

        :ok
    end
  end

  # ── helpers ──────────────────────────────────────────────────────

  # Extra fields merged by the generic ChainRunner into output + broadcast. code/
  # test_code/summary are already in the pipeline result; status is computed here.
  defp base_output(result, status) do
    %{status: status}
    |> maybe_put(:code, result[:code])
    |> maybe_put(:test_code, result[:test_code])
  end

  defp update_generation_status(api, status) do
    gen_status = if status == :completed, do: "completed", else: "partial"
    Apis.update_api(api, %{generation_status: gen_status, generation_error: nil})
  end

  defp files_from_result(result) do
    source_files = result[:files] || fallback_source_files(result)
    test_files = result[:test_files] || fallback_test_files(result)
    all = source_files ++ test_files

    if result[:documentation_md] do
      all ++ [%{path: "/README.md", content: result[:documentation_md], file_type: "doc"}]
    else
      all
    end
  end

  defp fallback_source_files(%{code: code}) when is_binary(code) and code != "",
    do: [%{path: "/src/handler.ex", content: code, file_type: "source"}]

  defp fallback_source_files(_result), do: []

  defp fallback_test_files(%{test_code: test_code}) when is_binary(test_code) and test_code != "",
    do: [%{path: "/test/handler_test.ex", content: test_code, file_type: "test"}]

  defp fallback_test_files(_result), do: []

  defp log_and_nil(what, run_id, reason) do
    Logger.warning("Failed to #{what} for run #{run_id}: #{inspect(reason)}")
    nil
  end

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)
end
