defmodule Blackboex.Agent.Session.ChainRunner do
  @moduledoc """
  Handles chain execution result processing for Agent.Session.
  """

  require Logger

  alias Blackboex.Agent.CodePipeline
  alias Blackboex.Agent.Session
  alias Blackboex.Agent.Session.SchemaRegistration
  alias Blackboex.Agent.Session.StreamManager
  alias Blackboex.Apis
  alias Blackboex.Conversations
  alias Blackboex.Telemetry.Events

  @spec run_chain(Blackboex.Agent.Session.t()) :: {:ok, map()} | {:error, term()}
  def run_chain(state) do
    api = Apis.get_api(state.organization_id, state.api_id)

    if is_nil(api) do
      {:error, :api_not_found}
    else
      broadcast_fn = StreamManager.build_broadcast_fn(state)

      opts = [
        broadcast_fn: broadcast_fn,
        run_id: state.run_id,
        conversation_id: state.conversation_id,
        user_id: state.user_id,
        token_callback: StreamManager.build_token_callback(state.run_id)
      ]

      case state.run_type do
        "edit" -> run_edit_pipeline(api, state, opts)
        _generation -> CodePipeline.run_multi_file_generation(api, state.trigger_message, opts)
      end
    end
  end

  @spec run_edit_pipeline(Blackboex.Apis.Api.t(), Blackboex.Agent.Session.t(), keyword()) ::
          {:ok, map()} | {:error, term()}
  def run_edit_pipeline(api, state, opts) do
    source_files = Apis.get_source_for_compilation(api.id)
    test_files = Apis.get_tests_for_running(api.id)

    current_files =
      Enum.map(source_files, &%{path: &1.path, content: &1.content, file_type: "source"})

    current_test_files =
      Enum.map(test_files, &%{path: &1.path, content: &1.content, file_type: "test"})

    CodePipeline.run_multi_file_edit(
      api,
      state.trigger_message,
      current_files,
      current_test_files,
      opts
    )
  end

  @spec handle_chain_success(Blackboex.Agent.Session.t(), map()) :: :ok
  def handle_chain_success(state, result) do
    run = Conversations.get_run!(state.run_id)

    if canceled_run?(run) do
      Logger.info("Skipping Agent success for cancelled run #{state.run_id}")
      :ok
    else
      do_handle_chain_success(state, run, result)
    end
  end

  defp do_handle_chain_success(state, run, result) do
    status = if Map.get(result, :partial, false), do: "partial", else: "completed"

    {:ok, run} =
      Conversations.complete_run(run, %{
        status: status,
        final_code: result[:code],
        final_test_code: result[:test_code],
        run_summary: result[:summary] || "Completed",
        error_summary: nil
      })

    run = persist_usage_metrics(state, run, result)
    persistence_result = save_api_and_version(state, run, result, status)
    finalize_chain_success(state, run, result, status, persistence_result)
  end

  defp persist_usage_metrics(state, run, result) do
    usage = result[:usage] || %{}
    event_count = Conversations.next_sequence(state.run_id)

    case Conversations.update_run_metrics(run, %{
           input_tokens: Map.get(usage, :input_tokens, 0),
           output_tokens: Map.get(usage, :output_tokens, 0),
           cost_cents: cost_cents(usage),
           event_count: event_count
         }) do
      {:ok, updated_run} -> updated_run
      {:error, _reason} -> run
    end
  end

  defp finalize_chain_success(
         %{run_type: "edit"} = state,
         _run,
         _result,
         _status,
         {:error, _reason}
       ) do
    handle_chain_failure(state, edit_proposal_persistence_error())
  end

  defp finalize_chain_success(state, run, result, status, persistence_result) do
    maybe_register_generation_schema(state, status)
    update_conversation_stats(state, result[:usage] || %{})
    persist_completion_event(state, result, status, persistence_result)
    emit_run_telemetry(state, run, status)
    broadcast_completion(state, result, status, persistence_result)
  end

  defp maybe_register_generation_schema(%{run_type: "generation"} = state, "completed") do
    SchemaRegistration.register_and_extract_schema(state.api_id, state.organization_id)
  end

  defp maybe_register_generation_schema(_state, _status), do: :ok

  defp broadcast_completion(state, result, status, persistence_result) do
    completion_payload =
      %{
        code: result[:code],
        test_code: result[:test_code],
        summary: result[:summary],
        run_id: state.run_id,
        status: status
      }
      |> maybe_put(:proposal_id, proposal_id_from_persistence(persistence_result))

    Session.broadcast(state.run_id, {:agent_completed, completion_payload})
    Logger.info("Agent session completed for run #{state.run_id} with status #{status}")
  end

  @spec handle_chain_failure(Blackboex.Agent.Session.t(), term()) :: :ok
  def handle_chain_failure(state, error) do
    run = Conversations.get_run!(state.run_id)
    error_msg = Session.format_error(error)

    if canceled_run?(run) do
      Logger.info("Skipping Agent failure for cancelled run #{state.run_id}: #{error_msg}")
      :ok
    else
      Conversations.complete_run(run, %{
        status: "failed",
        error_summary: error_msg
      })

      api = Apis.get_api(state.organization_id, state.api_id)

      if api do
        current_report = api.validation_report || %{}
        failed_report = Map.put(current_report, "overall", "fail")

        Apis.update_api(api, %{
          generation_status: "failed",
          generation_error: String.slice(error_msg, 0, 5000),
          validation_report: failed_report
        })
      end

      update_conversation_stats(state)

      Conversations.append_event(%{
        run_id: state.run_id,
        conversation_id: state.conversation_id,
        event_type: "status_change",
        content: "failed",
        metadata: %{"error" => error_msg}
      })

      emit_run_telemetry(state, run, "failed")

      Session.broadcast(state.run_id, {
        :agent_failed,
        %{error: error_msg, run_id: state.run_id}
      })

      Logger.warning("Agent session failed for run #{state.run_id}: #{error_msg}")
    end
  end

  @spec handle_circuit_open(Blackboex.Agent.Session.t()) :: :ok
  def handle_circuit_open(state) do
    run = Conversations.get_run!(state.run_id)

    Conversations.complete_run(run, %{
      status: "failed",
      error_summary: "LLM provider circuit breaker is open. Please try again later."
    })

    Conversations.append_event(%{
      run_id: state.run_id,
      conversation_id: state.conversation_id,
      event_type: "error",
      content: "Circuit breaker open for LLM provider"
    })

    Session.broadcast(state.run_id, {
      :agent_failed,
      %{error: "LLM provider temporarily unavailable", run_id: state.run_id}
    })
  end

  @spec save_api_and_version(
          Blackboex.Agent.Session.t(),
          Blackboex.Conversations.Run.t(),
          map(),
          String.t()
        ) ::
          :ok | {:ok, Blackboex.Apis.ApiEditProposal.t()} | {:error, term()}
  def save_api_and_version(state, run, result, status) do
    api = Apis.get_api(state.organization_id, state.api_id)

    cond do
      is_nil(api) ->
        :ok

      state.run_type == "edit" ->
        create_edit_proposal_from_result(api, state, result, status)

      result[:code] ->
        case update_api_from_result(api, result, status) do
          {:ok, updated_api} ->
            maybe_create_version(updated_api, run, state, result, status)

          {:error, reason} ->
            Logger.warning("Failed to update API #{state.api_id}: #{inspect(reason)}")
        end

      true ->
        gen_status = if status == "completed", do: "completed", else: "partial"
        Apis.update_api(api, %{generation_status: gen_status, generation_error: nil})
    end
  end

  @spec update_api_from_result(Blackboex.Apis.Api.t(), map(), String.t()) ::
          {:ok, Blackboex.Apis.Api.t()} | {:error, Ecto.Changeset.t()}
  def update_api_from_result(api, result, status) do
    gen_status = if status == "completed", do: "completed", else: "partial"

    attrs =
      %{generation_status: gen_status, generation_error: nil}
      |> maybe_put(:documentation_md, result[:documentation_md])

    Apis.upsert_files(api, files_from_result(result), %{source: "generation"})
    Apis.update_api(api, attrs)
  end

  @spec maybe_create_version(
          Blackboex.Apis.Api.t(),
          Blackboex.Conversations.Run.t(),
          Blackboex.Agent.Session.t(),
          map(),
          String.t()
        ) ::
          :ok | term()
  def maybe_create_version(_api, _run, _state, _result, status) when status != "completed",
    do: :ok

  def maybe_create_version(api, run, state, _result, _status) do
    version_source = if state.run_type == "generation", do: "generation", else: "chat_edit"

    case Apis.create_version(api, %{
           source: version_source,
           prompt: state.trigger_message,
           compilation_status: "success",
           created_by_id: state.user_id
         }) do
      {:ok, version} ->
        Conversations.complete_run(run, %{api_version_id: version.id})

      {:error, reason} ->
        Logger.warning("Failed to create version for run #{state.run_id}: #{inspect(reason)}")
    end
  end

  @spec update_conversation_stats(Blackboex.Agent.Session.t()) :: :ok | term()
  @spec update_conversation_stats(Blackboex.Agent.Session.t(), map()) :: :ok | term()
  def update_conversation_stats(state, usage \\ %{}) do
    conversation = Conversations.get_conversation(state.conversation_id)

    if conversation do
      Conversations.increment_conversation_stats(
        conversation,
        total_runs: 1,
        total_input_tokens: Map.get(usage, :input_tokens, 0) || 0,
        total_output_tokens: Map.get(usage, :output_tokens, 0) || 0,
        total_cost_cents: cost_cents(usage)
      )
    end
  end

  @spec emit_run_telemetry(
          Blackboex.Agent.Session.t(),
          Blackboex.Conversations.Run.t(),
          String.t()
        ) :: :ok
  def emit_run_telemetry(state, run, status) do
    Events.emit_agent_run(%{
      run_id: state.run_id,
      run_type: state.run_type,
      status: status,
      duration_ms: run.duration_ms || 0,
      iteration_count: run.iteration_count,
      cost_cents: run.cost_cents
    })
  end

  # ── Private helpers ────────────────────────────────────────────

  @spec canceled_run?(Blackboex.Conversations.Run.t()) :: boolean()
  defp canceled_run?(%{status: "cancelled"}), do: true
  defp canceled_run?(_run), do: false

  @spec create_edit_proposal_from_result(
          Blackboex.Apis.Api.t(),
          Blackboex.Agent.Session.t(),
          map(),
          String.t()
        ) :: :ok | {:ok, Blackboex.Apis.ApiEditProposal.t()} | {:error, term()}
  defp create_edit_proposal_from_result(api, state, result, status) do
    files = files_from_result(result)

    if files == [] do
      update_api_generation_status(api, status)
    else
      case Apis.get_edit_proposal_by_run(api.organization_id, state.run_id) do
        nil ->
          insert_edit_proposal(api, state, result, status, files)

        proposal ->
          {:ok, proposal}
      end
    end
  end

  @spec insert_edit_proposal(
          Blackboex.Apis.Api.t(),
          Blackboex.Agent.Session.t(),
          map(),
          String.t(),
          [map()]
        ) :: {:ok, Blackboex.Apis.ApiEditProposal.t()} | {:error, term()}
  defp insert_edit_proposal(api, state, result, status, files) do
    proposal_attrs = %{
      run_id: state.run_id,
      created_by_id: state.user_id,
      summary: result[:summary] || state.trigger_message,
      files: files,
      api_attrs: %{} |> maybe_put(:documentation_md, result[:documentation_md]),
      validation_metadata: validation_metadata_for_proposal(api, state, status)
    }

    case Apis.create_edit_proposal(api, proposal_attrs) do
      {:ok, _proposal} = ok ->
        update_api_generation_status(api, status)
        ok

      {:error, reason} = error ->
        Logger.warning(
          "Failed to create edit proposal for run #{state.run_id}: #{inspect(reason)}"
        )

        error
    end
  end

  @spec update_api_generation_status(Blackboex.Apis.Api.t(), String.t()) ::
          :ok | {:error, term()}
  defp update_api_generation_status(api, status) do
    gen_status = if status == "completed", do: "completed", else: "partial"

    case Apis.update_api(api, %{generation_status: gen_status, generation_error: nil}) do
      {:ok, _api} ->
        :ok

      {:error, reason} = error ->
        Logger.warning("Failed to update API #{api.id} generation status: #{inspect(reason)}")
        error
    end
  end

  @spec validation_metadata_for_proposal(
          Blackboex.Apis.Api.t(),
          Blackboex.Agent.Session.t(),
          String.t()
        ) :: map()
  defp validation_metadata_for_proposal(_api, %{run_type: "edit"}, status) do
    %{"run_status" => status}
  end

  defp validation_metadata_for_proposal(api, _state, status) do
    (api.validation_report || %{})
    |> Map.put("run_status", status)
  end

  @spec proposal_id_from_persistence(term()) :: Ecto.UUID.t() | nil
  defp proposal_id_from_persistence({:ok, %{id: proposal_id}}), do: proposal_id
  defp proposal_id_from_persistence(_persistence_result), do: nil

  @spec edit_proposal_persistence_error() :: String.t()
  defp edit_proposal_persistence_error,
    do: "Failed to save edit proposal. Please try again."

  @spec files_from_result(map()) :: [map()]
  defp files_from_result(result) do
    source_files = result[:files] || fallback_source_files(result)
    test_files = result[:test_files] || fallback_test_files(result)
    all_files = source_files ++ test_files

    if result[:documentation_md] do
      all_files ++ [%{path: "/README.md", content: result[:documentation_md], file_type: "doc"}]
    else
      all_files
    end
  end

  @spec fallback_source_files(map()) :: [map()]
  defp fallback_source_files(%{code: code}) when is_binary(code) and code != "" do
    [%{path: "/src/handler.ex", content: code, file_type: "source"}]
  end

  defp fallback_source_files(_result), do: []

  @spec fallback_test_files(map()) :: [map()]
  defp fallback_test_files(%{test_code: test_code})
       when is_binary(test_code) and test_code != "" do
    [%{path: "/test/handler_test.ex", content: test_code, file_type: "test"}]
  end

  defp fallback_test_files(_result), do: []

  @spec cost_cents(map()) :: non_neg_integer()
  defp cost_cents(usage) when is_map(usage) do
    Map.get(usage, :cost_cents, 0) || Map.get(usage, "cost_cents", 0) || 0
  end

  defp cost_cents(_usage), do: 0

  @spec persist_completion_event(Blackboex.Agent.Session.t(), map(), String.t(), term()) ::
          :ok | {:ok, term()} | {:error, term()}
  defp persist_completion_event(state, result, status, persistence_result) do
    metadata =
      %{"summary" => result[:summary] || ""}
      |> maybe_put("proposal_id", proposal_id_from_persistence(persistence_result))
      |> maybe_put("cost_cents", cost_cents(result[:usage] || %{}))

    Conversations.append_event(%{
      run_id: state.run_id,
      conversation_id: state.conversation_id,
      event_type: "status_change",
      content: status,
      metadata: metadata
    })
  end

  @spec maybe_put(map(), term(), term()) :: map()
  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)
end
