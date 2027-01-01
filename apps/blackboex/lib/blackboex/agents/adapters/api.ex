defmodule Blackboex.Agents.Adapters.Api do
  @moduledoc """
  API family adapter for the unified `Blackboex.Agents` runtime — the most
  complex family. `Agent.CodePipeline` does the work: examples, code, checks, docs.

  Two things make the API agent richer than the other families, both handled
  without changing the generic runtime contract:

    * **Intermediate events during the run.** The pipeline emits a step/file/tool
      event stream. `run_pipeline/3` wires it through
      `Adapters.Api.PipelineBridge`, which persists unified `AgentEvent`s
      (`tool_call`/`tool_result`, using the tool_* columns the schema already
      has) and broadcasts the rich tuples (`:agent_action`/`:tool_result`/
      `:file_*`/`:agent_streaming`) on the topic of the API.
    * **Multi-entity artifact.** `apply_result/2` creates a durable
      `ArtifactProposal` for API agent output. Files, versions, schema
      extraction, and runtime promotion happen only when the user accepts that
      proposal through `Blackboex.ArtifactProposals.accept_proposal/3`.

  API no longer exposes separate generation/edit execution branches. Every
  direct run is an `:edit` change run: it reads the current files, plans the
  target multi-file artifact, and emits a reviewable proposal. Failure flips
  `Api.generation_status` through the optional `on_failure/2` and `on_cancel/1` callbacks.
  """

  @behaviour Blackboex.Agents.Adapter

  require Logger

  alias Blackboex.Agent.CodePipeline
  alias Blackboex.AgentConversations.AgentRun
  alias Blackboex.Agents.Adapters.Api.PipelineBridge
  alias Blackboex.Agents.PlanGenerator
  alias Blackboex.Apis
  alias Blackboex.Apis.Api
  alias Blackboex.ArtifactProposals
  alias Blackboex.Docs.DocGenerator
  alias Blackboex.LLM.PromptFragments
  alias Blackboex.Tables

  @impl true
  def subject_type, do: :api

  @impl true
  def timeout_ms, do: :timer.minutes(20)

  @impl true
  def authorize(:start, %{organization: %{id: org_id}}, %Api{organization_id: org_id})
      when not is_nil(org_id),
      do: :ok

  def authorize(_action, _scope, _subject), do: {:error, :unauthorized}

  @impl true
  def load_subject(run), do: Apis.get_api(run.organization_id, run.subject_id)

  @impl true
  def build_run_args(%Api{}, _message, _opts), do: %{run_type: :edit, input: %{}}

  @impl true
  def run_pipeline(%AgentRun{} = run, _token_sink, opts) do
    case load_subject(run) do
      nil ->
        {:error, :api_not_found}

      %Api{} = api ->
        pipeline_opts = [
          broadcast_fn: PipelineBridge.build_broadcast_fn(run),
          token_callback: PipelineBridge.build_token_callback(run),
          run_id: run.id,
          user_id: run.user_id,
          history: opts[:history],
          on_usage: opts[:on_usage],
          on_partial: &opts[:on_partial].(with_report(&1))
        ]

        with {:ok, result} <- change(api, opts[:request], pipeline_opts),
             do: {:ok, with_report(result)}
    end
  end

  # The checks run in this process, and the proposal is written in another one
  defp with_report(result), do: Map.put(result, :validation_report, PipelineBridge.report())

  defp change(api, request, opts) do
    current_files =
      api.id
      |> Apis.get_source_for_compilation()
      |> Enum.map(&%{path: &1.path, content: &1.content, file_type: "source"})

    current_test_files =
      api.id
      |> Apis.get_tests_for_running()
      |> Enum.map(&%{path: &1.path, content: &1.content, file_type: "test"})

    CodePipeline.run(
      api,
      request,
      current_files,
      current_test_files,
      opts
    )
  end

  @impl true
  def apply_result(%AgentRun{} = run, result) do
    status = if Map.get(result, :partial, false), do: :partial, else: :completed

    case load_subject(run) do
      nil -> {:error, :api_not_found}
      %Api{} = api -> apply_to(api, run, result, status)
    end
  end

  # The answer to a question changes nothing
  defp apply_to(api, _run, %{kind: :explain}, status) do
    _ = update_generation_status(api, status)
    {:ok, :no_artifact}
  end

  defp apply_to(api, run, result, status), do: propose(api, run, result, status)

  defp propose(api, run, result, status) do
    files = changed_files(api, result)

    if files == [] do
      _ = update_generation_status(api, status)
      {:ok, base_output(result, status)}
    else
      create_proposal(api, run, result, status, files)
    end
  end

  defp create_proposal(api, run, result, status, files) do
    case ArtifactProposals.get_proposal_by_run(api.organization_id, run.id) do
      nil -> insert_proposal(api, run, result, status, files)
      proposal -> {:ok, base_output(result, status) |> Map.put(:proposal_id, proposal.id)}
    end
  end

  defp insert_proposal(api, run, result, status, files) do
    attrs = %{
      run_id: run.id,
      created_by_id: run.user_id,
      summary: result[:summary] || run.trigger_message,
      payload: %{
        files: files,
        api_attrs:
          (result[:sample] || %{})
          |> maybe_put(:documentation_md, result[:documentation_md])
          |> maybe_put(:description, description(api, run, result))
      },
      validation_metadata: proposal_validation_metadata(result, status)
    }

    case ArtifactProposals.create_proposal(api, attrs) do
      {:ok, proposal} ->
        _ = update_generation_status(api, status)
        {:ok, base_output(result, status) |> Map.put(:proposal_id, proposal.id)}

      {:error, reason} ->
        Logger.warning("Failed to create artifact proposal for run #{run.id}: #{inspect(reason)}")
        {:error, reason}
    end
  end

  # An API that starts from a request has it as its description. It becomes old with the first change, so the
  # docs say it better. What a person wrote stays
  defp description(%{description: same}, %{trigger_message: same}, result),
    do: DocGenerator.opening(result[:documentation_md])

  defp description(_api, _run, _result), do: nil

  defp proposal_validation_metadata(result, status) do
    report = result[:validation_report] || %{}
    good? = status == :completed and "fail" not in Map.values(report)

    Map.merge(report, %{
      "run_status" => to_string(status),
      "overall" => if(good?, do: "pass", else: "fail")
    })
  end

  @impl true
  def supports_planning?, do: true

  @impl true
  def plan_pipeline(%AgentRun{} = run, _token_sink, opts) do
    content =
      case load_subject(run) do
        %Api{} = api -> current_source(api)
        nil -> ""
      end

    PlanGenerator.generate(run, %{
      subject_label: "an HTTP API",
      data:
        "#{PromptFragments.api_reach()}\n#{run.project_id |> Tables.list() |> Tables.describe()}",
      current_content: content,
      user_request: run.trigger_message,
      history: opts[:history],
      on_usage: opts[:on_usage]
    })
  end

  defp current_source(%Api{id: api_id}) do
    api_id
    |> Apis.get_source_for_compilation()
    |> Enum.map_join("\n\n", fn file -> "# #{file.path}\n#{file.content}" end)
  end

  # As it was before the run: whoever opens the API again must not find it busy
  @impl true
  def on_cancel(%AgentRun{} = run) do
    with %Api{} = api <- load_subject(run),
         do: Apis.update_api(api, %{generation_status: nil, generation_error: nil})

    :ok
  end

  @impl true
  def on_failure(%AgentRun{} = run, reason) do
    case load_subject(run) do
      nil ->
        :ok

      %Api{} = api ->
        Apis.update_api(api, %{
          generation_status: "failed",
          generation_error: String.slice(reason, 0, 5000)
        })

        :ok
    end
  end

  # ── helpers ──────────────────────────────────────────────────────

  # Extra fields merged by the generic ChainRunner into output + broadcast. code/
  # test_code/summary are already in the pipeline result; status is computed here.
  defp base_output(result, status) do
    %{status: status}
    |> maybe_put(:code, result[:code])
    |> maybe_put(:test_code, result[:test_code])
  end

  defp update_generation_status(api, status) do
    gen_status = if status == :completed, do: "completed", else: "partial"
    Apis.update_api(api, %{generation_status: gen_status, generation_error: nil})
  end

  # The result has all the files of the API, and the proposal only what is different
  defp changed_files(api, result) do
    current = Map.new(Apis.list_files(api.id), &{&1.path, &1.content})

    docs =
      if result[:documentation_md],
        do: [%{path: "/README.md", content: result.documentation_md, file_type: "doc"}],
        else: []

    Enum.reject(
      (result[:files] || []) ++ (result[:test_files] || []) ++ docs,
      &(current[&1.path] == &1.content)
    )
  end

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)
end
