defmodule Blackboex.Agents.Adapters.Page do
  @moduledoc """
  Page family adapter for the unified `Blackboex.Agents` runtime.

  The call is `PageAgent.ContentPipeline`. The chat shows a whole page while it arrives
  (`kind: :content`) and the answer to a question (`kind: :explain`), but not the edits of a part.

  Unlike the Playground adapter, the page's current content (`content_before`)
  is NOT carried in the run `input` — a page can hold up to ~1MB of markdown and
  that would bloat the Oban queue. `run_pipeline/3` instead reads the page fresh
  from the DB so the LLM always sees the latest content even if the job queued.
  """

  @behaviour Blackboex.Agents.Adapter

  alias Blackboex.Agents.FenceStream
  alias Blackboex.Agents.PlanGenerator
  alias Blackboex.Agents.TextAnswer
  alias Blackboex.ArtifactProposals
  alias Blackboex.PageAgent.ContentPipeline
  alias Blackboex.Pages
  alias Blackboex.Pages.Page

  @impl true
  def subject_type, do: :page

  @impl true
  def timeout_ms, do: :timer.minutes(10)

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
    {title, content_before} =
      case load_subject(run) do
        %Page{title: title, content: content} -> {title, content || ""}
        nil -> {nil, ""}
      end

    ContentPipeline.run(run.run_type, opts[:request], content_before,
      title: title,
      run_id: run.id,
      token_callback: token_sink,
      history: opts[:history] || [],
      on_usage: opts[:on_usage],
      project_id: run.project_id,
      organization_id: run.organization_id,
      user_id: run.user_id
    )
  end

  @impl true
  def apply_result(_run, %{kind: :explain}), do: {:ok, :no_artifact}

  def apply_result(run, %{content: content}) do
    case load_subject(run) do
      nil -> {:error, :page_not_found}
      %Page{} = page -> ArtifactProposals.propose_for_run(page, run, %{"content" => content})
    end
  end

  @impl true
  def supports_planning?, do: true

  @impl true
  def plan_pipeline(run, _token_sink, opts) do
    content =
      case load_subject(run) do
        %Page{content: c} -> c || ""
        nil -> ""
      end

    PlanGenerator.generate(run, %{
      subject_label: "a page of text",
      current_content: content,
      user_request: run.trigger_message,
      history: opts[:history],
      on_usage: opts[:on_usage]
    })
  end

  # ── Streaming ─────────────────────────────────────────────

  # Tildes are preferred: the content can have its own blocks with backticks
  defp stream_config,
    do: TextAnswer.stream_config(:content, ~r/(?:^|\n)(~{3,}|`{3,})(?:markdown|md)?\s*\n/)

  @impl true
  def initial_stream_state, do: FenceStream.new()

  @impl true
  def parse_stream_chunk(state, token), do: FenceStream.push(state, token, stream_config())

  @impl true
  def flush_stream(state), do: FenceStream.flush(state, stream_config())
end
