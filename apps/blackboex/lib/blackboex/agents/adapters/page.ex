defmodule Blackboex.Agents.Adapters.Page do
  @moduledoc """
  Page family adapter for the unified `Blackboex.Agents` runtime.

  Reuses the existing markdown content pipeline (`PageAgent.ContentPipeline`,
  `ContentParser`, `Prompts`) unchanged. The `~~~markdown` / ```` ``` ```` fence
  state machine that used to live in `PageAgent.StreamManager` is relocated here
  as a pure `parse_stream_chunk/2` (emitting `kind: :content` deltas), so the
  generic `Agents.StreamManager` owns only buffering + broadcasting.

  Unlike the Playground adapter, the page's current content (`content_before`)
  is NOT carried in the run `input` — a page can hold up to ~1MB of markdown and
  that would bloat the Oban queue. `run_pipeline/3` instead reads the page fresh
  from the DB so the LLM always sees the latest content even if the job queued.
  """

  @behaviour Blackboex.Agents.Adapter

  alias Blackboex.Agents.PlanGenerator
  alias Blackboex.ArtifactProposals
  alias Blackboex.PageAgent.ContentPipeline
  alias Blackboex.Pages
  alias Blackboex.Pages.Page

  @min_flush_chars 20

  @impl true
  def subject_type, do: :page

  @impl true
  def timeout_ms, do: :timer.minutes(3)

  @impl true
  def authorize(:start, %{organization: %{id: org_id}}, %Page{organization_id: org_id})
      when not is_nil(org_id),
      do: :ok

  def authorize(_action, _scope, _subject), do: {:error, :unauthorized}

  @impl true
  def load_subject(run), do: Pages.get_page(run.project_id, run.subject_id)

  @impl true
  def build_run_args(%Page{} = page, _message, _opts) do
    run_type = if String.trim(page.content || "") == "", do: :generate, else: :edit
    # content_before is read fresh from the DB in run_pipeline/3 (see moduledoc).
    %{run_type: run_type, input: %{}}
  end

  @impl true
  def run_pipeline(run, token_sink, opts) do
    content_before =
      case load_subject(run) do
        %Page{content: content} -> content || ""
        nil -> ""
      end

    ContentPipeline.run(run.run_type, run.trigger_message, content_before,
      run_id: run.id,
      token_callback: token_sink,
      history: opts[:history] || [],
      project_id: run.project_id,
      organization_id: run.organization_id,
      user_id: run.user_id
    )
  end

  @impl true
  def apply_result(run, %{content: content}) do
    case load_subject(run) do
      nil -> {:error, :page_not_found}
      %Page{} = page -> upsert_proposal_for_run(page, run, content)
    end
  end

  defp upsert_proposal_for_run(page, run, content) do
    case ArtifactProposals.get_proposal_by_run(page.organization_id, run.id) do
      nil -> create_proposal(page, run, content)
      proposal -> {:ok, %{proposal_id: proposal.id}}
    end
  end

  defp create_proposal(page, run, content) do
    attrs = %{
      run_id: run.id,
      created_by_id: run.user_id,
      summary: run.trigger_message,
      payload: %{"content" => content}
    }

    case ArtifactProposals.create_proposal(page, attrs) do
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
        %Page{content: c} -> c || ""
        nil -> ""
      end

    PlanGenerator.generate(run, %{
      subject_label: "markdown documentation page",
      current_content: content,
      user_request: run.trigger_message
    })
  end

  # ── Streaming fence parser (relocated from the old StreamManager) ──────
  #
  # State machine over accumulated tokens. Accepts either tilde fences
  # (preferred — they allow nested ```` ``` ```` code blocks inside the page
  # content) or backtick fences. The opener must be at line start.
  #   :before_fence — looking for the opening ~~~markdown / ``` line.
  #   :inside_fence — emitting content as `kind: :content` until the close.
  #   :after_fence  — closing fence seen; further tokens (e.g. Summary:) ignored.

  @open_fence ~r/(?:^|\n)(~~~|```)(?:markdown|md)?\s*\n/
  @close_fences %{
    "~~~" => ~r/(?:^|\n)~~~(?:$|\n)/,
    "```" => ~r/(?:^|\n)```(?:$|\n)/
  }

  @impl true
  def initial_stream_state,
    do: %{accum: "", mode: :before_fence, flush: "", emitted: 0, fence: nil}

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
    {[%{kind: :content, delta: buf}], %{state | flush: ""}}
  end

  def flush_stream(state), do: {[], %{state | flush: ""}}

  defp try_open_fence(state) do
    case Regex.run(@open_fence, state.accum, return: :index) do
      [{start, len}, {fence_start, fence_len}] ->
        content_start = start + len
        fence = binary_slice_safe(state.accum, fence_start, fence_len)

        # Re-enter inside-fence handling so a close fence arriving in the same
        # token transitions to :after_fence instead of leaking later tokens.
        try_continue_or_close(%{
          state
          | mode: :inside_fence,
            emitted: content_start,
            fence: fence
        })

      nil ->
        {[], state}
    end
  end

  defp try_continue_or_close(state) do
    rest = binary_slice_safe(state.accum, state.emitted)

    case find_close_fence(rest, state.fence) do
      nil ->
        emit_pending(state)

      {close_start, _close_len} ->
        to_emit = binary_slice_safe(rest, 0, close_start)
        {messages, state} = flush_with(state, to_emit, force: true)
        {messages, %{state | emitted: state.emitted + close_start, mode: :after_fence}}
    end
  end

  defp find_close_fence(rest, fence) do
    case Regex.run(Map.fetch!(@close_fences, fence), rest, return: :index) do
      [{pos, _len}] ->
        newline_offset = if binary_slice_safe(rest, pos, 1) == "\n", do: 1, else: 0
        {pos + newline_offset, 3}

      nil ->
        nil
    end
  end

  defp emit_pending(state) do
    new_chunk = binary_slice_safe(state.accum, state.emitted)

    if new_chunk == "" do
      {[], state}
    else
      flush_with(%{state | emitted: state.emitted + byte_size(new_chunk)}, new_chunk, [])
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
        {[%{kind: :content, delta: buf}], %{state | flush: ""}}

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
