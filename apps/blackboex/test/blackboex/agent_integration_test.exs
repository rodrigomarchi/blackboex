defmodule Blackboex.AgentIntegrationTest do
  @moduledoc """
  End-to-end characterization of the API family on the unified `Blackboex.Agents`
  runtime: `Agent.start_edit/3 → :agents queue →
  Agents.KickoffWorker → Agents.Session → Agents.ChainRunner → Adapters.Api
  (real CodePipeline) → AgentConversations + Apis`.

  `Agent.CodePipelineTest` covers what the pipeline writes. This covers the start and the
  failure: without a usable result the run fails (`:agent_run_failed`) and
  `Adapters.Api.on_failure/2` flips `Api.generation_status` to `"failed"`.
  """
  use Blackboex.DataCase, async: false
  use Oban.Testing, repo: Blackboex.Repo

  @moduletag :integration
  @moduletag :capture_log

  import Mox

  alias Blackboex.Agent
  alias Blackboex.AgentConversations
  alias Blackboex.Agents.Adapters.Api, as: ApiAdapter
  alias Blackboex.Agents.ChainRunner
  alias Blackboex.Agents.KickoffWorker
  alias Blackboex.Agents.Session
  alias Blackboex.Agents.Topics
  alias Blackboex.Apis
  alias Blackboex.ArtifactProposals

  @edit_result %{
    summary: "edited",
    code: "def handle(p), do: p",
    files: [%{path: "/src/handler.ex", content: "def handle(p), do: p", file_type: "source"}],
    input_tokens: 1,
    output_tokens: 1,
    cost_micros: 0
  }

  setup :set_mox_global

  setup do
    :ok
  end

  defp api_subject(api) do
    %{
      type: :api,
      id: api.id,
      organization_id: api.organization_id,
      project_id: api.project_id
    }
  end

  defp running_run(api, user, attrs \\ %{}) do
    {:ok, conv} = AgentConversations.get_or_create_active_conversation(api_subject(api))

    {:ok, run} =
      AgentConversations.create_run(
        Map.merge(
          %{
            conversation_id: conv.id,
            subject_type: :api,
            subject_id: api.id,
            organization_id: api.organization_id,
            project_id: api.project_id,
            user_id: user.id,
            run_type: :edit,
            trigger_message: "build it",
            input: %{}
          },
          attrs
        )
      )

    {:ok, _} = AgentConversations.mark_run_running(run)
    {conv, AgentConversations.get_run!(run.id)}
  end

  defp session(run), do: %Session{run_id: run.id, adapter: ApiAdapter}

  describe "Agent.start_edit/3" do
    setup [:create_user_and_org]

    test "enqueues the run and shows that the API is generating", %{
      user: user,
      org: org
    } do
      api = api_fixture(%{user: user, org: org})
      scope = %{user: %{id: user.id}, organization: %{id: org.id}}

      assert {:ok, api_id} = Agent.start_edit(api, scope, "  build a calculator  ")
      assert api_id == api.id

      assert_enqueued(
        worker: KickoffWorker,
        args: %{
          "subject_type" => "api",
          "subject_id" => api.id,
          "run_type" => "edit",
          "trigger_message" => "build a calculator",
          "adapter" => "Elixir.Blackboex.Agents.Adapters.Api"
        }
      )

      # all API agent work flips the in-flight status immediately
      assert Apis.get_api(org.id, api.id).generation_status == "generating"
    end

    test "edit on a blank api still runs the unified edit flow", %{
      user: user,
      org: org
    } do
      api = api_fixture(%{user: user, org: org})
      scope = %{user: %{id: user.id}, organization: %{id: org.id}}

      assert Apis.get_source_for_compilation(api.id) == []
      assert {:ok, _api_id} = Agent.start_edit(api, scope, "create a factorial API")

      assert_enqueued(
        worker: KickoffWorker,
        args: %{"subject_id" => api.id, "run_type" => "edit"}
      )

      assert Apis.get_api(org.id, api.id).generation_status == "generating"
    end

    test "rejects an api outside the scope org", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})
      other_org = org_fixture(%{user: user})

      assert {:error, :unauthorized} =
               Agent.start_edit(
                 api,
                 %{user: %{id: user.id}, organization: %{id: other_org.id}},
                 "x"
               )

      refute_enqueued(worker: KickoffWorker)
    end

    test "second concurrent start of the returns :agent_busy", %{
      user: user,
      org: org
    } do
      api = api_fixture(%{user: user, org: org})
      scope = %{user: %{id: user.id}, organization: %{id: org.id}}

      assert {:ok, _} = Agent.start_edit(api, scope, "first")
      assert {:error, :agent_busy} = Agent.start_edit(api, scope, "second")
    end
  end

  describe "Agents.ChainRunner with the API adapter (failure path)" do
    setup [:create_user_and_org]

    test "no usable result → failed run + :agent_run_failed + generation_status failed",
         %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})
      {_conv, run} = running_run(api, user)
      Topics.subscribe(run.subject_type, run.subject_id)

      # The pipeline calls the LLM; return empty so it cannot produce code.
      stub(Blackboex.LLM.ClientMock, :stream_text, fn _p, _o ->
        {:error, "llm down"}
      end)

      assert {:error, _reason} = ChainRunner.run_chain(session(run))

      :ok = ChainRunner.handle_chain_failure(session(run), "boom")

      assert AgentConversations.get_run!(run.id).status == :failed
      assert_receive {:agent_run_failed, %{reason: _}}, 500

      # on_failure flips the API generation status.
      assert Apis.get_api(org.id, api.id).generation_status == "failed"
    end

    test "late edit success does not create a proposal after cancellation",
         %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})
      {_conv, run} = running_run(api, user, %{run_type: :edit, trigger_message: "edit it"})
      {:ok, _} = AgentConversations.cancel_run(run)
      Topics.subscribe(run.subject_type, run.subject_id)

      :ok =
        ChainRunner.handle_chain_success(session(run), @edit_result)

      assert AgentConversations.get_run!(run.id).status == :cancelled
      assert ArtifactProposals.list_pending_proposals(api) == []
      refute_receive {:agent_run_completed, _}, 100
    end

    test "successful edit proposal carries validation metadata for review",
         %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})
      {_conv, run} = running_run(api, user, %{run_type: :edit, trigger_message: "edit it"})

      report = %{"compilation" => "pass", "tests" => "pass"}
      result = Map.put(@edit_result, :validation_report, report)
      :ok = ChainRunner.handle_chain_success(session(run), result)

      proposal = ArtifactProposals.get_proposal_by_run(org.id, run.id)
      assert proposal.validation_metadata["compilation"] == "pass"
      assert proposal.validation_metadata["tests"] == "pass"
      assert proposal.validation_metadata["run_status"] == "completed"
      assert Apis.get_api(org.id, api.id).generation_status == "completed"
    end

    test "the answer to a question leaves no proposal", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})
      {_conv, run} = running_run(api, user, %{run_type: :edit, trigger_message: "why?"})

      :ok = ChainRunner.handle_chain_success(session(run), %{kind: :explain, summary: "Because."})

      assert ArtifactProposals.get_proposal_by_run(org.id, run.id) == nil
      assert Apis.get_api(org.id, api.id).generation_status == "completed"

      assert %{content: "Because."} =
               AgentConversations.thread_history(%{type: :api, id: api.id}) |> List.last()
    end

    test "the example that passed is the one of the API after the proposal is accepted",
         %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})
      {_conv, run} = running_run(api, user, %{run_type: :edit, trigger_message: "edit it"})
      sample = %{example_request: %{"weight" => 2.0}, example_response: %{"price" => 9.5}}

      result = Map.merge(@edit_result, %{sample: sample, documentation_md: "# Freight"})
      :ok = ChainRunner.handle_chain_success(session(run), result)

      proposal = ArtifactProposals.get_proposal_by_run(org.id, run.id)
      assert {:ok, _applied} = ArtifactProposals.accept_proposal(org.id, proposal.id)

      saved = Apis.get_api(org.id, api.id)
      assert Map.take(saved, Map.keys(sample)) == sample
      assert saved.documentation_md == "# Freight"
    end

    test "the docs say what the API is for, when its description is still the request", ctx do
      docs = "# Freight\n\nCalculates the price of a package.\n\n## Rules"

      for {description, after_it} <- [
            {"The south costs 10", "Calculates the price of a package."},
            {"Written by a person", "Written by a person"}
          ] do
        api = api_fixture(%{user: ctx.user, org: ctx.org, description: description})

        {_conv, run} =
          running_run(api, ctx.user, %{run_type: :edit, trigger_message: "The south costs 10"})

        result = Map.put(@edit_result, :documentation_md, docs)
        :ok = ChainRunner.handle_chain_success(session(run), result)
        proposal = ArtifactProposals.get_proposal_by_run(ctx.org.id, run.id)
        assert {:ok, _applied} = ArtifactProposals.accept_proposal(ctx.org.id, proposal.id)
        assert Apis.get_api(ctx.org.id, api.id).description == after_it
      end
    end
  end
end
