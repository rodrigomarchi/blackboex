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

  require Logger

  alias Blackboex.Agents.FenceStream
  alias Blackboex.Agents.PlanGenerator
  alias Blackboex.ArtifactProposals
  alias Blackboex.FlowAgent.DefinitionPipeline
  alias Blackboex.FlowAgent.Fix
  alias Blackboex.Flows
  alias Blackboex.Flows.Flow
  alias Blackboex.Knowledge
  alias Blackboex.Tables

  @max_definition_bytes 100_000

  @impl true
  def subject_type, do: :flow

  @impl true
  def timeout_ms, do: :timer.minutes(10)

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
  def build_run_args(%Flow{} = flow, _message, opts) do
    run_type = if empty_definition?(flow.definition), do: :generate, else: :edit
    # definition_before is read fresh from the DB in run_pipeline/3.
    failed_id = opts[:failed_execution_id]

    %{
      run_type: run_type,
      input: if(failed_id, do: %{"failed_execution_id" => failed_id}, else: %{})
    }
  end

  @impl true
  def run_pipeline(run, token_sink, opts) do
    flow = load_subject(run)
    definition_before = (flow && flow.definition) || %{}
    failed = Fix.failed_execution(run)

    DefinitionPipeline.run(run.run_type, message(opts[:request], failed), definition_before,
      run_id: run.id,
      token_callback: token_sink,
      history: opts[:history] || [],
      on_usage: opts[:on_usage],
      project_id: run.project_id,
      organization_id: run.organization_id,
      user_id: run.user_id,
      on_partial: opts[:on_partial],
      # A fix is tried with the input that failed
      flow: if(failed, do: nil, else: flow)
    )
    |> normalize_result()
    |> test_fix(failed)
  end

  defp message(request, nil), do: request
  defp message(request, failed), do: request <> "\n\n" <> Fix.prompt(failed)

  # A proposal without a test is still useful: the review shows that nobody tested it
  defp test_fix({:ok, %{kind: :edit, definition: definition}} = result, %{} = failed) do
    with {:error, reason} <- Fix.test(failed, definition),
         do: Logger.warning("Could not test the fix of #{failed.id}: #{inspect(reason)}")

    result
  end

  defp test_fix(result, _failed), do: result

  # Explain results carry `:answer`; give the generic runtime a `:summary` too.
  defp normalize_result({:ok, %{kind: :explain, answer: answer} = result}) do
    {:ok, Map.put(result, :summary, answer)}
  end

  defp normalize_result(other), do: other

  @impl true
  def apply_result(_run, %{kind: :explain}), do: {:ok, :no_artifact}

  def apply_result(run, %{kind: :edit, definition: definition} = result) do
    case load_subject(run) do
      nil ->
        {:error, :flow_not_found}

      %Flow{} = flow ->
        ArtifactProposals.propose_for_run(flow, run, %{
          "definition" => definition,
          "examples" => result[:examples] || []
        })
    end
  end

  @impl true
  def supports_planning?, do: true

  @impl true
  def plan_pipeline(run, _token_sink, opts) do
    content =
      case load_subject(run) do
        %Flow{definition: definition} -> encode_definition(definition)
        nil -> ""
      end

    PlanGenerator.generate(run, %{
      subject_label: "an automation, made of steps",
      data:
        Tables.describe(Tables.list(run.project_id)) <>
          Knowledge.describe(Knowledge.list(run.project_id)),
      current_content: content,
      user_request: run.trigger_message,
      history: opts[:history],
      on_usage: opts[:on_usage]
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

  # ── Streaming ─────────────────────────────────────────────

  defp stream_config do
    %{
      kind: :definition,
      open: ~r/(~{3,}|`{3,})(?:json)?\s*\n/,
      # An explanation has no JSON
      prose: %{kind: :explain, after_bytes: 40, prefix: ~r/^\s*Answer:\s*/}
    }
  end

  @impl true
  def initial_stream_state, do: FenceStream.new()

  @impl true
  def parse_stream_chunk(state, token), do: FenceStream.push(state, token, stream_config())

  @impl true
  def flush_stream(state), do: FenceStream.flush(state, stream_config())
end
