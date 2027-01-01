defmodule Blackboex.Agents.Adapters.Playground do
  @moduledoc """
  Playground family adapter for the unified `Blackboex.Agents` runtime.

  The call is `PlaygroundAgent.CodePipeline`. The chat shows a whole code while it arrives
  (`kind: :code`) and the answer to a question (`kind: :explain`), but not the edits of a part.
  """

  @behaviour Blackboex.Agents.Adapter

  alias Blackboex.Agents.FenceStream
  alias Blackboex.Agents.PlanGenerator
  alias Blackboex.Agents.TextAnswer
  alias Blackboex.ArtifactProposals
  alias Blackboex.LLM.PromptFragments
  alias Blackboex.PlaygroundAgent.CodePipeline
  alias Blackboex.PlaygroundAgent.Project
  alias Blackboex.Playgrounds
  alias Blackboex.Playgrounds.Playground

  @impl true
  def subject_type, do: :playground

  @impl true
  def timeout_ms, do: :timer.minutes(10)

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
    CodePipeline.run(run.run_type, opts[:request], run.input["code_before"] || "",
      run_id: run.id,
      playground_id: run.subject_id,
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

  def apply_result(run, %{code: code}) do
    case load_subject(run) do
      nil ->
        {:error, :playground_not_found}

      %Playground{} = playground ->
        payload = %{"code" => code, "code_before" => run.input["code_before"] || ""}
        ArtifactProposals.propose_for_run(playground, run, payload)
    end
  end

  @impl true
  def supports_planning?, do: true

  @impl true
  def plan_pipeline(run, _token_sink, opts) do
    PlanGenerator.generate(run, %{
      subject_label: "a short script that runs by hand",
      data: PromptFragments.playground_reach() <> Project.describe(run.project_id),
      current_content: run.input["code_before"] || "",
      user_request: run.trigger_message,
      history: opts[:history],
      on_usage: opts[:on_usage]
    })
  end

  # ── Streaming ─────────────────────────────────────────────

  defp stream_config, do: TextAnswer.stream_config(:code, ~r/(`{3,})(?:elixir|ex)?\s*\n/)

  @impl true
  def initial_stream_state, do: FenceStream.new()

  @impl true
  def parse_stream_chunk(state, token), do: FenceStream.push(state, token, stream_config())

  @impl true
  def flush_stream(state), do: FenceStream.flush(state, stream_config())
end
