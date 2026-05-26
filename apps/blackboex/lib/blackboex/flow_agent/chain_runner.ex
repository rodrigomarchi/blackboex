defmodule Blackboex.FlowAgent.ChainRunner do
  @moduledoc """
  Runs the FlowAgent definition pipeline inside a Session's Task and
  translates the result back into persisted run state + PubSub broadcasts.
  """

  require Logger

  alias Blackboex.FlowAgent.DefinitionPipeline
  alias Blackboex.FlowAgent.Session
  alias Blackboex.FlowAgent.StreamManager
  alias Blackboex.FlowConversations
  alias Blackboex.Flows

  @llm_user_error "LLM request failed. Please try again."

  @type chain_result :: %{
          required(:kind) => :edit | :explain,
          optional(:definition) => map(),
          optional(:summary) => String.t(),
          optional(:answer) => String.t(),
          required(:input_tokens) => non_neg_integer(),
          required(:output_tokens) => non_neg_integer(),
          required(:cost_cents) => non_neg_integer()
        }

  @spec run_chain(Session.t()) :: {:ok, chain_result()} | {:error, term()}
  def run_chain(%Session{} = state) do
    token_callback = StreamManager.build_token_callback(state.run_id)

    history =
      state.flow_id
      |> FlowConversations.thread_history(limit: 10)
      |> drop_current_user_message(state.trigger_message)

    DefinitionPipeline.run(
      state.run_type,
      state.trigger_message,
      state.definition_before,
      run_id: state.run_id,
      token_callback: token_callback,
      history: history,
      project_id: state.project_id,
      organization_id: state.organization_id,
      user_id: state.user_id
    )
  rescue
    error ->
      Logger.warning("FlowAgent run_chain crashed: #{Exception.message(error)}")
      {:error, :run_chain_failed}
  catch
    # Sandbox owner exited (typical in tests) shows up as `(EXIT) shutdown`
    # from DBConnection.Holder.checkout. Convert to {:error, ...} so the
    # Session GenServer transitions through handle_chain_failure normally
    # instead of getting a `{:DOWN, ref, :process, _, reason}` with a noisy
    # crash report.
    :exit, reason ->
      Logger.warning("FlowAgent run_chain exited: #{inspect(reason)}")
      {:error, :run_chain_failed}
  end

  # The KickoffWorker already persisted the current user_message event before
  # the Session started; strip it from history so the LLM doesn't see the same
  # message twice (once as history, once as the current request).
  defp drop_current_user_message([], _message), do: []

  defp drop_current_user_message(history, message) do
    case List.last(history) do
      %{role: "user", content: ^message} -> Enum.drop(history, -1)
      _ -> history
    end
  end

  @spec handle_chain_success(Session.t(), chain_result()) :: :ok
  def handle_chain_success(state, %{kind: :explain} = result) do
    # DB persistence may fail if the database is unreachable (e.g. test sandbox
    # owner exited before the async chain task finished); we still want the
    # GenServer to stop normally so the broadcast is best-effort and we never
    # bubble an exception up to the supervisor.
    run = FlowConversations.get_run!(state.run_id)

    if canceled_run?(run) do
      Logger.info("Skipping FlowAgent explain success for canceled run #{state.run_id}")
      :ok
    else
      _ =
        FlowConversations.append_event(run, %{
          event_type: "completed",
          content: result.answer,
          metadata: %{
            kind: "explain",
            input_tokens: result.input_tokens,
            output_tokens: result.output_tokens,
            cost_cents: cost_cents(result)
          }
        })

      {:ok, completed} =
        FlowConversations.complete_run(run, %{
          run_summary: result.answer,
          input_tokens: result.input_tokens,
          output_tokens: result.output_tokens,
          cost_cents: cost_cents(result)
        })

      FlowConversations.increment_conversation_stats(
        FlowConversations.get_conversation(run.conversation_id),
        total_runs: 1,
        total_events: 2,
        total_input_tokens: result.input_tokens,
        total_output_tokens: result.output_tokens,
        total_cost_cents: cost_cents(result)
      )

      # No `definition` key — the LiveView's pattern-match for :run_completed
      # distinguishes explain vs. edit and skips the canvas reload for explain.
      payload = %{
        kind: :explain,
        answer: result.answer,
        run_id: state.run_id,
        run: completed
      }

      StreamManager.broadcast_run(state.run_id, {:run_completed, payload})
      StreamManager.broadcast_flow(state.flow_id, {:run_completed, Map.delete(payload, :run)})
      :ok
    end
  rescue
    error ->
      log_persistence_failure(:success, state.run_id, Exception.message(error), error)
      :ok
  catch
    :exit, reason ->
      log_persistence_failure(:success, state.run_id, inspect(reason), reason)
      :ok
  end

  def handle_chain_success(state, %{kind: :edit, definition: definition} = result) do
    run = FlowConversations.get_run!(state.run_id)

    if canceled_run?(run) do
      Logger.info("Skipping FlowAgent edit success for canceled run #{state.run_id}")
      :ok
    else
      flow = Flows.get_flow(state.organization_id, state.flow_id)
      scope = %{organization: %{id: state.organization_id}}

      case apply_edit(flow, definition, scope) do
        {:ok, _applied} ->
          _ =
            FlowConversations.append_event(run, %{
              event_type: "completed",
              content: result.summary,
              metadata: %{
                kind: "edit",
                input_tokens: result.input_tokens,
                output_tokens: result.output_tokens,
                cost_cents: cost_cents(result)
              }
            })

          {:ok, completed} =
            FlowConversations.complete_run(run, %{
              definition_after: definition,
              run_summary: result.summary,
              input_tokens: result.input_tokens,
              output_tokens: result.output_tokens,
              cost_cents: cost_cents(result)
            })

          FlowConversations.increment_conversation_stats(
            FlowConversations.get_conversation(run.conversation_id),
            total_runs: 1,
            total_events: 2,
            total_input_tokens: result.input_tokens,
            total_output_tokens: result.output_tokens,
            total_cost_cents: cost_cents(result)
          )

          payload = %{
            kind: :edit,
            definition: definition,
            summary: result.summary,
            run_id: state.run_id
          }

          StreamManager.broadcast_run(
            state.run_id,
            {:run_completed, Map.put(payload, :run, completed)}
          )

          StreamManager.broadcast_flow(state.flow_id, {:run_completed, payload})
          :ok

        {:error, reason} ->
          Logger.warning("record_ai_edit failed: #{inspect(reason)}")
          handle_chain_failure(state, "Failed to apply generated flow.")
      end
    end
  rescue
    error ->
      log_persistence_failure(:success, state.run_id, Exception.message(error), error)
      :ok
  catch
    :exit, reason ->
      log_persistence_failure(:success, state.run_id, inspect(reason), reason)
      :ok
  end

  @spec handle_chain_failure(Session.t(), term()) :: :ok
  def handle_chain_failure(state, error) do
    reason = format_error(error)

    # DB persistence may fail if the database is unreachable; we still want to
    # unblock the LiveView, so the broadcast must always fire.
    broadcast? =
      try do
        run = FlowConversations.get_run!(state.run_id)

        if canceled_run?(run) do
          Logger.info("Skipping FlowAgent failure for canceled run #{state.run_id}: #{reason}")
          false
        else
          _ = FlowConversations.append_event(run, %{event_type: "failed", content: reason})
          {:ok, _} = FlowConversations.fail_run(run, reason)
          true
        end
      rescue
        error ->
          log_persistence_failure(:failure, state.run_id, Exception.message(error), error)
          true
      catch
        # Sandbox owner gone (e.g. test exited before async chain finished) shows
        # up as `(EXIT) shutdown` from DBConnection.Holder.checkout — catch it so
        # the GenServer still terminates :normal.
        :exit, exit_reason ->
          log_persistence_failure(:failure, state.run_id, inspect(exit_reason), exit_reason)
          true
      end

    if broadcast? do
      StreamManager.broadcast_run(
        state.run_id,
        {:run_failed, %{reason: reason, run_id: state.run_id}}
      )

      StreamManager.broadcast_flow(
        state.flow_id,
        {:run_failed, %{reason: reason, run_id: state.run_id}}
      )
    end

    :ok
  end

  @spec handle_circuit_open(Session.t()) :: :ok
  def handle_circuit_open(state) do
    handle_chain_failure(state, "LLM circuit breaker is open; try again shortly")
  end

  # ── helpers ──────────────────────────────────────────────

  defp canceled_run?(%{status: "canceled"}), do: true
  defp canceled_run?(_run), do: false

  defp apply_edit(nil, _definition, _scope), do: {:error, :flow_not_found}

  defp apply_edit(flow, definition, scope) do
    Flows.record_ai_edit(flow, definition, scope)
  end

  defp cost_cents(result), do: Map.get(result, :cost_cents, 0) || 0

  # Persistence failures from rescue/catch blocks fall into two buckets:
  #
  #   * Real production bugs (e.g. a unique-constraint violation, a Postgres
  #     outage) — those should be logged at :error so they show up in alerts.
  #   * Test-only sandbox teardown — when the test process (sandbox owner)
  #     exits while the GenServer's async chain is still running, every
  #     subsequent DB op fails with a `DBConnection.ConnectionError "owner …
  #     exited"` or an `Ecto.NoResultsError` for the rolled-back run. Those
  #     are benign and should not pollute the suite output.
  defp log_persistence_failure(phase, run_id, message, raw) do
    if benign_sandbox_failure?(raw) do
      Logger.debug("FlowAgent #{phase} skipped after sandbox teardown for run #{run_id}")
    else
      Logger.error("FlowAgent handle_chain_#{phase} failed for run #{run_id}: #{message}")
    end
  end

  defp benign_sandbox_failure?(%Ecto.NoResultsError{}), do: true
  defp benign_sandbox_failure?(%DBConnection.ConnectionError{}), do: true

  defp benign_sandbox_failure?({{:shutdown, %DBConnection.ConnectionError{}}, _}), do: true
  defp benign_sandbox_failure?({:shutdown, %DBConnection.ConnectionError{}}), do: true
  defp benign_sandbox_failure?(_), do: false

  defp format_error({:crashed, reason}) do
    Logger.warning("FlowAgent task crashed: #{inspect(reason)}")
    "Agent process failed. Please try again."
  end

  defp format_error(:no_json_block), do: "model response did not contain a JSON block"

  defp format_error({:invalid_json, reason}) when is_binary(reason),
    do: "Invalid JSON: #{reason}"

  defp format_error({:invalid_json, reason}) do
    Logger.warning("FlowAgent invalid JSON error: #{inspect(reason)}")
    "Invalid JSON returned by the model."
  end

  defp format_error({:invalid_flow, reason}) when is_binary(reason),
    do: "Invalid flow: #{reason}"

  defp format_error({:invalid_flow, reason}) do
    Logger.warning("FlowAgent invalid flow error: #{inspect(reason)}")
    "Invalid flow returned by the model."
  end

  defp format_error(err) when is_binary(err) do
    if technical_error_string?(err), do: @llm_user_error, else: err
  end

  defp format_error(%{message: msg}) when is_binary(msg), do: format_error(msg)

  defp format_error(err) do
    Logger.warning("FlowAgent unexpected error: #{inspect(err)}")
    "Agent failed. Please try again."
  end

  defp technical_error_string?(error) do
    String.starts_with?(error, ["LLM call failed:", "LLM stream failed:"]) or
      String.contains?(error, ["%{", "#Ecto.", "#DBConnection.", "{:"])
  end
end
