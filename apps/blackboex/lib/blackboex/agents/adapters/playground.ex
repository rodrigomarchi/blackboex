defmodule Blackboex.Agents.Adapters.Playground do
  @moduledoc """
  Playground family adapter for the unified `Blackboex.Agents` runtime.

  Reuses the existing single-file code pipeline (`PlaygroundAgent.CodePipeline`,
  `CodeParser`, `Prompts`) unchanged. The ```elixir fence state machine that used
  to live in `PlaygroundAgent.StreamManager` is relocated here as a pure
  `parse_stream_chunk/2` (emitting `kind: :code` deltas), so the generic
  `Agents.StreamManager` owns only buffering + broadcasting.
  """

  @behaviour Blackboex.Agents.Adapter

  alias Blackboex.Agents.PlanGenerator
  alias Blackboex.ArtifactProposals
  alias Blackboex.PlaygroundAgent.CodePipeline
  alias Blackboex.Playgrounds
  alias Blackboex.Playgrounds.Playground

  @min_flush_chars 20

  @impl true
  def subject_type, do: :playground

  @impl true
  def timeout_ms, do: :timer.minutes(3)

  @impl true
  def authorize(:start, %{organization: %{id: org_id}}, %Playground{organization_id: org_id})
      when not is_nil(org_id),
      do: :ok

  def authorize(_action, _scope, _subject), do: {:error, :unauthorized}

  @impl true
  def load_subject(run), do: Playgrounds.get_playground(run.project_id, run.subject_id)

  @impl true
  def build_run_args(%Playground{} = playground, _message, _opts) do
    run_type = if String.trim(playground.code || "") == "", do: :generate, else: :edit
    %{run_type: run_type, input: %{"code_before" => playground.code || ""}}
  end

  @impl true
  def run_pipeline(run, token_sink, opts) do
    CodePipeline.run(run.run_type, run.trigger_message, run.input["code_before"] || "",
      run_id: run.id,
      token_callback: token_sink,
      history: opts[:history] || [],
      project_id: run.project_id,
      organization_id: run.organization_id,
      user_id: run.user_id
    )
  end

  @impl true
  def apply_result(run, %{code: code}) do
    case load_subject(run) do
      nil -> {:error, :playground_not_found}
      %Playground{} = playground -> upsert_proposal_for_run(playground, run, code)
    end
  end

  defp upsert_proposal_for_run(playground, run, code) do
    case ArtifactProposals.get_proposal_by_run(playground.organization_id, run.id) do
      nil -> create_proposal(playground, run, code)
      proposal -> {:ok, %{proposal_id: proposal.id}}
    end
  end

  defp create_proposal(playground, run, code) do
    attrs = %{
      run_id: run.id,
      created_by_id: run.user_id,
      summary: run.trigger_message,
      payload: %{"code" => code, "code_before" => run.input["code_before"] || ""}
    }

    case ArtifactProposals.create_proposal(playground, attrs) do
      {:ok, proposal} -> {:ok, %{proposal_id: proposal.id}}
      {:error, reason} -> {:error, reason}
    end
  end

  @impl true
  def supports_planning?, do: true

  @impl true
  def plan_pipeline(run, _token_sink, _opts) do
    PlanGenerator.generate(run, %{
      subject_label: "code playground (single-file snippet)",
      current_content: run.input["code_before"] || "",
      user_request: run.trigger_message
    })
  end

  # ── Streaming fence parser (relocated from the old StreamManager) ──────
  #
  # State machine over accumulated tokens:
  #   :before_fence — looking for the opening ```elixir / ```ex / ``` line.
  #   :inside_fence — emitting code as `kind: :code` until the closing ```.
  #   :after_fence  — closing fence seen; further tokens ignored.

  @impl true
  def initial_stream_state, do: %{accum: "", mode: :before_fence, flush: "", emitted: 0}

  @impl true
  def parse_stream_chunk(state, token) do
    state = %{state | accum: state.accum <> token}

    case state.mode do
      :before_fence -> try_open_fence(state)
      :inside_fence -> try_continue_or_close(state)
      :after_fence -> {[], state}
    end
  end

  @impl true
  def flush_stream(%{flush: buf, mode: :inside_fence} = state) when buf != "" do
    {[%{kind: :code, delta: buf}], %{state | flush: ""}}
  end

  def flush_stream(state), do: {[], %{state | flush: ""}}

  defp try_open_fence(state) do
    case Regex.run(~r/```(?:elixir|ex)?\s*\n/, state.accum, return: :index) do
      [{start, len}] ->
        code_start = start + len
        emit_pending(%{state | mode: :inside_fence, emitted: code_start}, force: true)

      nil ->
        {[], state}
    end
  end

  defp try_continue_or_close(state) do
    rest = binary_slice_safe(state.accum, state.emitted)

    case find_close_fence(rest) do
      nil ->
        emit_pending(state, [])

      {close_start, _close_len} ->
        to_emit = binary_slice_safe(rest, 0, close_start)
        {messages, state} = flush_with(state, to_emit, force: true)
        {messages, %{state | emitted: state.emitted + close_start, mode: :after_fence}}
    end
  end

  defp find_close_fence(rest) do
    case Regex.run(~r/(?:^|\n)```(?:$|\n)/, rest, return: :index) do
      [{pos, _len}] ->
        newline_offset = if binary_slice_safe(rest, pos, 1) == "\n", do: 1, else: 0
        {pos + newline_offset, 3}

      nil ->
        nil
    end
  end

  defp emit_pending(state, opts) do
    new_chunk = binary_slice_safe(state.accum, state.emitted)

    if new_chunk == "" do
      {[], state}
    else
      flush_with(%{state | emitted: state.emitted + byte_size(new_chunk)}, new_chunk, opts)
    end
  end

  defp flush_with(state, "", _opts), do: {[], state}

  defp flush_with(state, chunk, opts) do
    buf = state.flush <> chunk
    force? = Keyword.get(opts, :force, false)

    cond do
      buf == "" ->
        {[], state}

      force? or String.length(buf) >= @min_flush_chars or String.contains?(chunk, "\n") ->
        {[%{kind: :code, delta: buf}], %{state | flush: ""}}

      true ->
        {[], %{state | flush: buf}}
    end
  end

  defp binary_slice_safe(str, start) when is_binary(str) do
    size = byte_size(str)

    cond do
      start >= size -> ""
      start <= 0 -> str
      true -> binary_part(str, start, size - start)
    end
  end

  defp binary_slice_safe(str, start, len) when is_binary(str) do
    total = byte_size(str)

    cond do
      start >= total -> ""
      start + len > total -> binary_part(str, start, total - start)
      true -> binary_part(str, start, len)
    end
  end
end
