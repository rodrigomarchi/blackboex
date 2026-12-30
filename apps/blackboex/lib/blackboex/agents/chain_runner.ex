defmodule Blackboex.Agents.ChainRunner do
  @moduledoc """
  Runs an adapter's pipeline inside a `Blackboex.Agents.Session` Task and
  translates the result into persisted run state (`AgentConversations`) + unified
  PubSub broadcasts. Generic across all families — the family-specific work
  (prompt/pipeline, artifact application) is delegated to the adapter.
  """

  require Logger

  alias Blackboex.AgentConversations
  alias Blackboex.AgentConversations.AgentRun
  alias Blackboex.Agents.Session
  alias Blackboex.Agents.StreamManager
  alias Blackboex.Agents.Topics
  alias Blackboex.Plans

  @llm_user_error "LLM request failed. Please try again."

  @spec run_chain(Session.t()) :: {:ok, map()} | {:error, term()}
  def run_chain(%Session{} = state) do
    run = AgentConversations.get_run!(state.run_id)
    token_sink = StreamManager.build_token_sink(run, state.adapter)

    history =
      run
      |> subject_ref()
      |> AgentConversations.thread_history(limit: 10)
      |> drop_current_user_message(run.trigger_message)

    # A `:plan` run produces a reviewable plan (never touches the artifact); every
    # other run_type implements via the family pipeline.
    case run.run_type do
      :plan -> state.adapter.plan_pipeline(run, token_sink, history: history)
      _ -> state.adapter.run_pipeline(run, token_sink, history: history)
    end
  end

  # The KickoffWorker already persisted the current user_message; strip it from
  # history so the LLM doesn't see the same message twice.
  defp drop_current_user_message([], _message), do: []

  defp drop_current_user_message(history, message) do
    case List.last(history) do
      %{role: "user", content: ^message} -> Enum.drop(history, -1)
      _ -> history
    end
  end

  @spec handle_chain_success(Session.t(), map()) :: :ok
  def handle_chain_success(%Session{} = state, result) do
    run = AgentConversations.get_run!(state.run_id)

    cond do
      AgentRun.ended?(run) ->
        Logger.info("Skipping agent success for #{run.status} run #{run.id}")
        :ok

      run.run_type == :plan ->
        persist_plan(state, run, result)

      true ->
        apply_and_persist(state, run, result)
    end
  end

  # A `:plan` run persists its product as a polymorphic draft `Plan` (subject =
  # this run's subject) rather than mutating the artifact. The adapter only
  # produced the plan content; persistence is generic.
  defp persist_plan(state, run, result) do
    subject = plan_subject(run)

    plan_attrs = %{
      title: to_string(result[:title] || "Plan"),
      user_message: to_string(run.trigger_message || ""),
      markdown_body: to_string(result[:markdown] || ""),
      tasks: steps_to_tasks(result[:steps])
    }

    # create_draft_plan ignores the user arg (draft has no approver yet); the run
    # is linked separately after the plan is persisted.
    with {:ok, plan} <- Plans.create_draft_plan(subject, nil, plan_attrs),
         {:ok, plan} <- Plans.attach_run(plan, run.id) do
      in_tokens = int(result[:input_tokens])
      out_tokens = int(result[:output_tokens])
      cost = int(result[:cost_micros])

      _ =
        AgentConversations.append_event(run, %{
          event_type: :plan_drafted,
          role: :assistant,
          content: result[:summary],
          input_tokens: in_tokens,
          output_tokens: out_tokens,
          cost_micros: cost,
          metadata: %{"plan_id" => plan.id}
        })

      {:ok, _completed} =
        AgentConversations.complete_run(run, %{
          status: :completed,
          output: %{"kind" => "plan", "plan_id" => plan.id},
          run_summary: result[:summary],
          input_tokens: in_tokens,
          output_tokens: out_tokens,
          cost_micros: cost
        })

      AgentConversations.increment_conversation_stats(
        AgentConversations.get_conversation(run.conversation_id),
        total_runs: 1,
        total_events: 2,
        total_input_tokens: in_tokens,
        total_output_tokens: out_tokens,
        total_cost_micros: cost
      )

      Topics.broadcast(
        run,
        {:agent_run_completed,
         %{
           run_id: run.id,
           result: %{
             kind: :plan,
             plan_id: plan.id,
             title: result[:title],
             markdown: result[:markdown],
             steps: result[:steps] || []
           }
         }}
      )

      :ok
    else
      {:error, reason} ->
        Logger.warning("Failed to persist plan for run #{run.id}: #{inspect(reason)}")
        handle_chain_failure(state, "Failed to save the plan.")
    end
  end

  # The guard narrows `subject_type` (a nilable Ecto.Enum field) to the non-nil
  # atom union; `Ecto.UUID.cast!/1` re-types the UUID fields (which the schema
  # exposes loosely) to `Ecto.UUID.t()` (`<<_::288>>`), the precise type
  # `Plans.create_draft_plan/3` requires.
  defp plan_subject(%AgentRun{subject_type: type} = run)
       when type in [:api, :flow, :page, :playground] do
    %{
      type: type,
      id: Ecto.UUID.cast!(run.subject_id),
      project_id: Ecto.UUID.cast!(run.project_id)
    }
  end

  @spec steps_to_tasks(term()) :: [map()]
  defp steps_to_tasks(steps) when is_list(steps) do
    steps
    |> Enum.with_index()
    |> Enum.map(fn {step, idx} ->
      %{
        order: idx,
        title: step[:title] || step["title"],
        acceptance_criteria: step[:acceptance_criteria] || step["acceptance_criteria"] || []
      }
    end)
  end

  defp steps_to_tasks(_steps), do: []

  defp apply_and_persist(state, run, result) do
    case state.adapter.apply_result(run, result) do
      {:ok, applied} ->
        # An adapter may return a plain map of extra fields produced *during*
        # apply (e.g. the API agent's `proposal_id`/`api_version_id`/`status`).
        # Those flow into the persisted `output`, the broadcast `result`, and the
        # run-completion columns. Adapters returning a struct/atom (playground,
        # page, flow) contribute nothing extra — behavior unchanged.
        extra = applied_extra(applied)
        result = Map.merge(result, extra)

        in_tokens = int(result[:input_tokens])
        out_tokens = int(result[:output_tokens])
        cost = int(result[:cost_micros])

        _ =
          AgentConversations.append_event(run, %{
            event_type: :completed,
            role: :assistant,
            content: result[:summary],
            input_tokens: in_tokens,
            output_tokens: out_tokens,
            cost_micros: cost
          })

        {:ok, _completed} =
          AgentConversations.complete_run(run, %{
            status: Map.get(extra, :status, :completed),
            output: artifact_output(result),
            run_summary: result[:summary],
            input_tokens: in_tokens,
            output_tokens: out_tokens,
            cost_micros: cost,
            api_version_id: extra[:api_version_id]
          })

        AgentConversations.increment_conversation_stats(
          AgentConversations.get_conversation(run.conversation_id),
          total_runs: 1,
          total_events: 2,
          total_input_tokens: in_tokens,
          total_output_tokens: out_tokens,
          total_cost_micros: cost
        )

        Topics.broadcast(run, {:agent_run_completed, %{run_id: run.id, result: result}})
        :ok

      {:error, reason} ->
        Logger.warning("apply_result failed for run #{run.id}: #{inspect(reason)}")
        handle_chain_failure(state, "Failed to apply the generated result.")
    end
  end

  # Extra output fields an adapter produced during apply. Only a plain map (not a
  # struct) contributes; structs/atoms (the simpler families' applied subjects)
  # are ignored so their output/broadcast stay exactly as before.
  defp applied_extra(applied) when is_map(applied) and not is_struct(applied), do: applied
  defp applied_extra(_applied), do: %{}

  @spec handle_chain_failure(Session.t(), term()) :: :ok
  def handle_chain_failure(%Session{} = state, error) do
    reason = format_error(error)
    run = AgentConversations.get_run!(state.run_id)

    if AgentRun.ended?(run) do
      Logger.info("Skipping agent failure for #{run.status} run #{run.id}: #{reason}")
      :ok
    else
      _ = AgentConversations.append_event(run, %{event_type: :failed, content: reason})
      {:ok, _} = AgentConversations.fail_run(run, reason)
      Topics.broadcast(run, {:agent_run_failed, %{run_id: run.id, reason: reason}})
      maybe_on_failure(state.adapter, run, reason)
      :ok
    end
  end

  # Optional per-family failure side effect (e.g. the API adapter flips
  # Api.generation_status to "failed"). No-op for adapters that don't export it.
  defp maybe_on_failure(adapter, run, reason) do
    if Code.ensure_loaded?(adapter) and function_exported?(adapter, :on_failure, 2) do
      adapter.on_failure(run, reason)
    end

    :ok
  end

  @spec handle_circuit_open(Session.t()) :: :ok
  def handle_circuit_open(%Session{} = state) do
    handle_chain_failure(state, "LLM circuit breaker is open; try again shortly")
  end

  @doc "Ends a run whose session died: a crash or a deploy interrupted it."
  @spec handle_interruption(Session.t()) :: :ok
  def handle_interruption(%Session{} = state) do
    handle_chain_failure(state, "The agent was interrupted. Please try again.")
  end

  # ── helpers ──────────────────────────────────────────────

  defp subject_ref(%AgentRun{} = run) do
    %{
      type: run.subject_type,
      id: run.subject_id,
      organization_id: run.organization_id,
      project_id: run.project_id
    }
  end

  # Variant artifact payload (e.g. %{code: ...} / %{definition: ...}) minus the
  # cross-agent metric/summary keys that have their own typed run columns.
  defp artifact_output(result) do
    Map.drop(result, [:summary, :input_tokens, :output_tokens, :cost_micros])
  end

  defp int(nil), do: 0
  defp int(n) when is_integer(n), do: n
  defp int(_), do: 0

  defp format_error({:crashed, reason}) do
    Logger.warning("Agent task crashed: #{inspect(reason)}")
    "Agent process failed. Please try again."
  end

  defp format_error(err) when is_binary(err) do
    if technical_error_string?(err), do: @llm_user_error, else: err
  end

  defp format_error(%{message: msg}) when is_binary(msg), do: format_error(msg)

  defp format_error(err) do
    Logger.warning("Agent unexpected error: #{inspect(err)}")
    "Agent failed. Please try again."
  end

  defp technical_error_string?(error) do
    String.starts_with?(error, ["LLM call failed:", "LLM stream failed:"]) or
      String.contains?(error, ["%{", "#Ecto.", "#DBConnection.", "{:"])
  end
end
