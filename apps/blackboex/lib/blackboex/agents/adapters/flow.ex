defmodule Blackboex.Agents.Adapters.Flow do
  @moduledoc """
  Flow family adapter for the unified `Blackboex.Agents` runtime.

  Reuses the existing definition pipeline (`FlowAgent.DefinitionPipeline`,
  `DefinitionParser`, `AutoLayout`, `Prompts`) unchanged. The richer Flow
  streaming state machine that used to live in `FlowAgent.StreamManager` is
  relocated here as a pure `parse_stream_chunk/2`.

  ## Two result kinds — edit vs explain

  The LLM decides (not the run_type): a `~~~json` fenced response is an **edit**
  (a new flow `definition`), bare prose is an **explain** (an answer, no artifact).
  The pipeline returns `%{kind: :edit, definition, summary, ...}` or
  `%{kind: :explain, answer, ...}`. To fit the generic runtime — which always
  uses `result[:summary]` for the completed event + `run_summary`, and stores
  `output = result − summary/tokens` — `run_pipeline/3` normalizes an explain
  result to also carry `summary: answer`. `apply_result/2` then applies the
  definition for edits and is a no-op for explains. The unified `output` jsonb
  thus holds `%{kind: :edit, definition}` or `%{kind: :explain, answer}`, and the
  `:agent_run_completed` broadcast carries the full result so the LiveView can
  reload the canvas (edit) or just show the answer (explain).

  Streaming emits `kind: :definition` (inside the JSON fence) or `kind: :explain`
  (conversational prose) deltas. As with Page, `definition_before` is read fresh
  from the DB in `run_pipeline/3` rather than carried in the run `input`.
  """

  @behaviour Blackboex.Agents.Adapter

  alias Blackboex.Agents.PlanGenerator
  alias Blackboex.ArtifactProposals
  alias Blackboex.FlowAgent.DefinitionPipeline
  alias Blackboex.Flows
  alias Blackboex.Flows.Flow

  @max_definition_bytes 100_000
  @min_flush_chars 20
  # Bytes accumulated without a fence before committing to explain (prose) mode.
  @explain_threshold_bytes 40

  @open_fence ~r/(?:~~~|```)(?:json)?\s*\n/
  @close_fence ~r/(?:^|\n)(?:~~~|```)(?:$|\n)/
  @answer_prefix ~r/^\s*Answer:\s*/s

  @impl true
  def subject_type, do: :flow

  @impl true
  def timeout_ms, do: :timer.minutes(3)

  # Org ownership AND the definition-size pre-flight live here — `authorize/3` is
  # the only adapter seam that sees the subject before enqueue.
  @impl true
  def authorize(:start, %{organization: %{id: org_id}}, %Flow{organization_id: org_id} = flow)
      when not is_nil(org_id) do
    check_definition_size(flow.definition)
  end

  def authorize(_action, _scope, _subject), do: {:error, :unauthorized}

  @impl true
  def load_subject(run), do: Flows.get_flow(run.organization_id, run.subject_id)

  @impl true
  def build_run_args(%Flow{} = flow, _message, _opts) do
    run_type = if empty_definition?(flow.definition), do: :generate, else: :edit
    # definition_before is read fresh from the DB in run_pipeline/3.
    %{run_type: run_type, input: %{}}
  end

  @impl true
  def run_pipeline(run, token_sink, opts) do
    definition_before =
      case load_subject(run) do
        %Flow{definition: definition} -> definition || %{}
        nil -> %{}
      end

    DefinitionPipeline.run(run.run_type, run.trigger_message, definition_before,
      run_id: run.id,
      token_callback: token_sink,
      history: opts[:history] || [],
      project_id: run.project_id,
      organization_id: run.organization_id,
      user_id: run.user_id
    )
    |> normalize_result()
  end

  # Explain results carry `:answer`; give the generic runtime a `:summary` too.
  defp normalize_result({:ok, %{kind: :explain, answer: answer} = result}) do
    {:ok, Map.put(result, :summary, answer)}
  end

  defp normalize_result(other), do: other

  @impl true
  def apply_result(_run, %{kind: :explain}), do: {:ok, :no_artifact}

  def apply_result(run, %{kind: :edit, definition: definition}) do
    case load_subject(run) do
      nil -> {:error, :flow_not_found}
      %Flow{} = flow -> upsert_proposal_for_run(flow, run, definition)
    end
  end

  defp upsert_proposal_for_run(flow, run, definition) do
    case ArtifactProposals.get_proposal_by_run(flow.organization_id, run.id) do
      nil -> create_proposal(flow, run, definition)
      proposal -> {:ok, %{proposal_id: proposal.id}}
    end
  end

  defp create_proposal(flow, run, definition) do
    attrs = %{
      run_id: run.id,
      created_by_id: run.user_id,
      summary: run.trigger_message,
      payload: %{"definition" => definition}
    }

    case ArtifactProposals.create_proposal(flow, attrs) do
      {:ok, proposal} -> {:ok, %{proposal_id: proposal.id}}
      {:error, reason} -> {:error, reason}
    end
  end

  @impl true
  def supports_planning?, do: true

  @impl true
  def plan_pipeline(run, _token_sink, _opts) do
    content =
      case load_subject(run) do
        %Flow{definition: definition} -> encode_definition(definition)
        nil -> ""
      end

    PlanGenerator.generate(run, %{
      subject_label: "automation flow (JSON node/edge definition)",
      current_content: content,
      user_request: run.trigger_message
    })
  end

  defp encode_definition(nil), do: ""

  defp encode_definition(definition) when is_map(definition) do
    case Jason.encode(definition, pretty: true) do
      {:ok, json} -> json
      {:error, _} -> ""
    end
  end

  defp check_definition_size(nil), do: :ok
  defp check_definition_size(def) when def == %{}, do: :ok

  defp check_definition_size(definition) when is_map(definition) do
    case Jason.encode(definition) do
      {:ok, json} when byte_size(json) <= @max_definition_bytes -> :ok
      {:ok, _json} -> {:error, :definition_too_large}
      {:error, _} -> {:error, :definition_invalid}
    end
  end

  defp empty_definition?(nil), do: true
  defp empty_definition?(def) when def == %{}, do: true
  defp empty_definition?(%{"nodes" => []}), do: true
  defp empty_definition?(_), do: false

  # ── Streaming fence parser (relocated from the old StreamManager) ──────
  #
  # 4-state machine over accumulated tokens:
  #   :before_fence — look for the ~~~json / ``` opener; if 40+ bytes accumulate
  #                   without a fence, commit to explain mode (strip `Answer:`).
  #   :inside_fence — emit JSON as `kind: :definition` until the close fence.
  #   :in_explain   — emit conversational prose as `kind: :explain`.
  #   :after_fence  — close fence seen; further tokens ignored.

  @impl true
  def initial_stream_state, do: %{accum: "", mode: :before_fence, flush: "", emitted: 0}

  @impl true
  def parse_stream_chunk(state, token) do
    state = %{state | accum: state.accum <> token}

    case state.mode do
      :before_fence -> try_open_or_explain(state)
      :inside_fence -> try_continue_or_close(state)
      :in_explain -> emit_pending(state, :explain)
      :after_fence -> {[], state}
    end
  end

  @impl true
  def flush_stream(%{flush: buf, mode: :inside_fence} = state) when buf != "" do
    {[%{kind: :definition, delta: buf}], %{state | flush: ""}}
  end

  def flush_stream(%{flush: buf, mode: :in_explain} = state) when buf != "" do
    {[%{kind: :explain, delta: buf}], %{state | flush: ""}}
  end

  def flush_stream(state), do: {[], %{state | flush: ""}}

  defp try_open_or_explain(state) do
    case Regex.run(@open_fence, state.accum, return: :index) do
      [{start, len}] ->
        content_start = start + len

        emit_pending(%{state | mode: :inside_fence, emitted: content_start}, :definition,
          force: true
        )

      nil ->
        maybe_switch_to_explain(state)
    end
  end

  defp maybe_switch_to_explain(state) do
    if byte_size(state.accum) >= @explain_threshold_bytes do
      offset = explain_content_offset(state.accum)
      emit_pending(%{state | mode: :in_explain, emitted: offset}, :explain)
    else
      {[], state}
    end
  end

  defp explain_content_offset(accum) do
    case Regex.run(@answer_prefix, accum, return: :index) do
      [{_, len}] -> len
      nil -> 0
    end
  end

  defp try_continue_or_close(state) do
    rest = binary_slice_safe(state.accum, state.emitted)

    case find_close_fence(rest) do
      nil ->
        emit_pending(state, :definition)

      {close_start, _close_len} ->
        to_emit = binary_slice_safe(rest, 0, close_start)
        {messages, state} = flush_with(state, to_emit, :definition, force: true)
        {messages, %{state | emitted: state.emitted + close_start, mode: :after_fence}}
    end
  end

  defp find_close_fence(rest) do
    case Regex.run(@close_fence, rest, return: :index) do
      [{pos, _len}] ->
        newline_offset = if binary_slice_safe(rest, pos, 1) == "\n", do: 1, else: 0
        {pos + newline_offset, 3}

      nil ->
        nil
    end
  end

  defp emit_pending(state, kind, opts \\ []) do
    new_chunk = binary_slice_safe(state.accum, state.emitted)

    if new_chunk == "" do
      {[], state}
    else
      flush_with(%{state | emitted: state.emitted + byte_size(new_chunk)}, new_chunk, kind, opts)
    end
  end

  defp flush_with(state, "", _kind, _opts), do: {[], state}

  defp flush_with(state, chunk, kind, opts) do
    buf = state.flush <> chunk
    force? = Keyword.get(opts, :force, false)

    cond do
      buf == "" ->
        {[], state}

      force? or String.length(buf) >= @min_flush_chars or String.contains?(chunk, "\n") ->
        {[%{kind: kind, delta: buf}], %{state | flush: ""}}

      true ->
        {[], %{state | flush: buf}}
    end
  end

  defp binary_slice_safe(str, start) when is_binary(str) do
    size = byte_size(str)

    cond do
      start >= size -> ""
      start <= 0 -> str
      true -> safe_binary_part(str, start, size - start)
    end
  end

  defp binary_slice_safe(str, start, len) when is_binary(str) do
    total = byte_size(str)

    cond do
      start >= total -> ""
      start + len > total -> safe_binary_part(str, start, total - start)
      true -> safe_binary_part(str, start, len)
    end
  end

  # Guard against codepoint splits: never emit invalid UTF-8; wait for more tokens.
  defp safe_binary_part(str, start, len) do
    slice = binary_part(str, start, len)
    if String.valid?(slice), do: slice, else: ""
  end
end
