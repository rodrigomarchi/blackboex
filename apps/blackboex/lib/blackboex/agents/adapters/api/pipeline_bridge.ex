defmodule Blackboex.Agents.Adapters.Api.PipelineBridge do
  @moduledoc """
  Bridges the API `CodePipeline`'s rich, multi-step event stream onto the unified
  runtime — the part of the API agent that the generic `Agents.StreamManager`
  (token-deltas only) can't express.

  Ports the old `Agent.Session.{StreamManager,EventTranslator}`:

    * `build_token_callback/1` — streams LLM tokens as `:agent_streaming`
      `%{delta, path}` on the unified run topic, tracking the current file via the
      process dictionary (so multi-file generation keeps coherent stream state).
    * `build_broadcast_fn/1` — translates each pipeline event
      (`:step_started`/`:step_completed`/`:step_failed`/`:file_started`/
      `:file_completed`) into (a) a persisted unified `AgentEvent`
      (`tool_call`/`tool_result` with the tool_* columns the schema already has)
      and (b) the same rich PubSub tuple (`:agent_action`/`:tool_result`/
      `:file_*`/`:manifest_ready`) the LiveView consumes — now on the unified run
      topic. It also incrementally writes `Api.validation_report` (generation only).

  Everything runs inside the chain Task; the process dictionary is task-local.
  """

  require Logger

  alias Blackboex.AgentConversations
  alias Blackboex.AgentConversations.AgentRun
  alias Blackboex.Agents.Topics
  alias Blackboex.Apis

  @stream_buffer_key :api_stream_buffer
  @stream_file_key :api_current_streaming_file
  @stream_content_key :api_current_streaming_content
  @min_flush_chars 20

  # ── Token streaming ──────────────────────────────────────────────

  @spec build_token_callback(Ecto.UUID.t()) :: (String.t() -> :ok)
  def build_token_callback(run_id) when is_binary(run_id) do
    Process.put(@stream_buffer_key, "")
    Process.put(@stream_file_key, nil)
    Process.put(@stream_content_key, "")

    fn token ->
      buffer = Process.get(@stream_buffer_key, "") <> token
      Process.put(@stream_content_key, Process.get(@stream_content_key, "") <> token)

      if String.length(buffer) >= @min_flush_chars or String.contains?(token, "\n") do
        Process.put(@stream_buffer_key, "")
        broadcast_streaming(run_id, buffer)
      else
        Process.put(@stream_buffer_key, buffer)
      end

      :ok
    end
  end

  defp flush_stream(run_id) do
    buffer = Process.get(@stream_buffer_key, "")

    if buffer != "" do
      Process.put(@stream_buffer_key, "")
      broadcast_streaming(run_id, buffer)
    end

    :ok
  end

  defp broadcast_streaming(run_id, delta) do
    path = Process.get(@stream_file_key)
    Topics.broadcast_run(run_id, {:agent_streaming, %{delta: delta, path: path, run_id: run_id}})
  end

  # ── Pipeline event translation ───────────────────────────────────

  @spec build_broadcast_fn(AgentRun.t()) :: (term() -> :ok)
  def build_broadcast_fn(%AgentRun{} = run) do
    fn event -> translate(event, run) end
  end

  defp translate({:step_started, %{step: step}}, %AgentRun{} = run) do
    flush_stream(run.id)
    tool_name = step_to_tool_name(step)

    persist_event(run, %{
      event_type: :tool_call,
      role: :tool,
      tool_name: tool_name,
      tool_input: %{}
    })

    Topics.broadcast_run(run.id, {:agent_action, %{tool: tool_name, args: %{}, run_id: run.id}})
  end

  defp translate({:step_completed, %{step: step} = payload}, %AgentRun{} = run) do
    tool_name = step_to_tool_name(step)
    success = Map.get(payload, :success, true)
    content = extract_step_content(payload)

    AgentConversations.touch_run(run.id)

    persist_event(run, %{
      event_type: :tool_result,
      role: :tool,
      tool_name: tool_name,
      tool_success: success,
      content: String.slice(content, 0, 10_000)
    })

    Topics.broadcast_run(
      run.id,
      {:tool_result,
       %{
         tool: tool_name,
         success: success,
         summary: String.slice(content, 0, 200),
         content: String.slice(content, 0, 50_000),
         run_id: run.id
       }}
    )

    persist_validation_result(run, step, success, payload)
    maybe_broadcast_manifest_ready(step, payload, run.id)
  end

  defp translate({:step_failed, %{step: step, error: error}}, %AgentRun{} = run) do
    tool_name = step_to_tool_name(step)

    persist_event(run, %{
      event_type: :tool_result,
      role: :tool,
      tool_name: tool_name,
      tool_success: false,
      content: error
    })

    Topics.broadcast_run(
      run.id,
      {:tool_result,
       %{
         tool: tool_name,
         success: false,
         summary: String.slice(error, 0, 200),
         content: error,
         run_id: run.id
       }}
    )

    persist_validation_result(run, step, false, %{content: error})
  end

  defp translate({:file_started, payload}, %AgentRun{} = run) do
    flush_stream(run.id)
    Process.put(@stream_file_key, Map.get(payload, :path))
    Process.put(@stream_content_key, "")
    Topics.broadcast_run(run.id, {:file_started, Map.put(payload, :run_id, run.id)})
  end

  defp translate({:file_completed, payload}, %AgentRun{} = run) do
    flush_stream(run.id)
    Process.put(@stream_file_key, nil)
    Process.put(@stream_content_key, "")
    Topics.broadcast_run(run.id, {:file_completed, Map.put(payload, :run_id, run.id)})
  end

  defp translate(_event, _run), do: :ok

  defp persist_event(run, attrs) do
    case AgentConversations.append_event(run, attrs) do
      {:ok, _} ->
        :ok

      {:error, changeset} ->
        Logger.warning("Failed to persist API agent event: #{inspect(changeset.errors)}")
        :ok
    end
  end

  # ── Incremental validation report (generation only) ──────────────

  defp persist_validation_result(%AgentRun{run_type: :edit}, _step, _success, _payload), do: :ok

  defp persist_validation_result(%AgentRun{} = run, step, success, payload) do
    case step_to_validation_attrs(step, success, payload) do
      nil -> :ok
      attrs -> update_api_validation_report(attrs, run.subject_id, run.organization_id)
    end
  rescue
    e ->
      Logger.warning("Failed to persist validation result: #{Exception.message(e)}")
      :ok
  end

  defp update_api_validation_report(attrs, api_id, org_id) do
    case Apis.get_api(org_id, api_id) do
      nil ->
        :ok

      api ->
        merged = Map.merge(api.validation_report || %{}, attrs)
        Apis.update_api(api, %{validation_report: merged})
        :ok
    end
  end

  @spec step_to_validation_attrs(atom(), boolean(), map()) :: map() | nil
  def step_to_validation_attrs(:formatting, true, _payload),
    do: %{"format" => "pass", "format_issues" => []}

  def step_to_validation_attrs(:formatting, false, %{content: error}),
    do: %{"format" => "fail", "format_issues" => [error]}

  def step_to_validation_attrs(:compiling, true, _payload),
    do: %{"compilation" => "pass", "compilation_errors" => []}

  def step_to_validation_attrs(:compiling, false, %{content: errors}),
    do: %{"compilation" => "fail", "compilation_errors" => String.split(errors, "\n")}

  def step_to_validation_attrs(:linting, success, %{content: content}) do
    %{
      "credo" => if(success, do: "pass", else: "fail"),
      "credo_issues" => if(success, do: [], else: String.split(content, "\n"))
    }
  end

  def step_to_validation_attrs(:running_tests, success, %{content: content}) do
    %{
      "tests" => if(success, do: "pass", else: "fail"),
      "test_results" => parse_test_results(content)
    }
  end

  def step_to_validation_attrs(:submitting, _success, _payload), do: %{"overall" => "pass"}
  def step_to_validation_attrs(_step, _success, _payload), do: nil

  defp parse_test_results(content) do
    content
    |> String.split("\n")
    |> Enum.reduce([], fn line, acc ->
      trimmed = String.trim(line)

      cond do
        String.starts_with?(trimmed, "✓ ") ->
          [%{"name" => String.trim_leading(trimmed, "✓ "), "status" => "passed"} | acc]

        String.starts_with?(trimmed, "FAIL: ") ->
          [%{"name" => String.trim_leading(trimmed, "FAIL: "), "status" => "failed"} | acc]

        true ->
          acc
      end
    end)
    |> Enum.reverse()
  end

  defp maybe_broadcast_manifest_ready(:planning_files, payload, run_id) do
    case Map.get(payload, :manifest) do
      files when is_list(files) ->
        Topics.broadcast_run(run_id, {:manifest_ready, %{manifest: files, run_id: run_id}})

      _ ->
        :ok
    end
  end

  defp maybe_broadcast_manifest_ready(_step, _payload, _run_id), do: :ok

  defp extract_step_content(%{manifest: files}) when is_list(files) and files != [] do
    Enum.map_join(files, ", ", &(&1["path"] || ""))
  end

  defp extract_step_content(payload) do
    Enum.find_value([:content, :code, :test_code], "", fn key ->
      case Map.get(payload, key) do
        c when is_binary(c) and c != "" -> c
        _ -> nil
      end
    end)
  end

  @spec step_to_tool_name(atom()) :: String.t()
  def step_to_tool_name(:generating_code), do: "generate_code"
  def step_to_tool_name(:formatting), do: "format_code"
  def step_to_tool_name(:compiling), do: "compile_code"
  def step_to_tool_name(:linting), do: "lint_code"
  def step_to_tool_name(:fixing_compilation), do: "compile_code"
  def step_to_tool_name(:fixing_lint), do: "lint_code"
  def step_to_tool_name(:generating_tests), do: "generate_tests"
  def step_to_tool_name(:generating_docs), do: "generate_docs"
  def step_to_tool_name(:running_tests), do: "run_tests"
  def step_to_tool_name(:fixing_tests), do: "run_tests"
  def step_to_tool_name(:submitting), do: "submit_code"
  def step_to_tool_name(:planning_files), do: "plan_files"
  def step_to_tool_name(:generating_helpers), do: "generate_helpers"
  def step_to_tool_name(_), do: "unknown"
end
