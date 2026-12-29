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

  alias Blackboex.Agents.FenceStream
  alias Blackboex.Agents.PlanGenerator
  alias Blackboex.ArtifactProposals
  alias Blackboex.PlaygroundAgent.CodePipeline
  alias Blackboex.Playgrounds
  alias Blackboex.Playgrounds.Playground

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

  # ── Streaming ─────────────────────────────────────────────

  defp stream_config, do: %{kind: :code, open: ~r/(```)(?:elixir|ex)?\s*\n/}

  @impl true
  def initial_stream_state, do: FenceStream.new()

  @impl true
  def parse_stream_chunk(state, token), do: FenceStream.push(state, token, stream_config())

  @impl true
  def flush_stream(state), do: FenceStream.flush(state, stream_config())
end
