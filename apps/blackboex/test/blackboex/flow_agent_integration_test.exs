defmodule Blackboex.FlowAgentIntegrationTest do
  @moduledoc """
  End-to-end characterization of the Flow family on the unified
  `Blackboex.Agents` runtime: `FlowAgent.start/3 → :agents queue → Agents.Session
  → Agents.ChainRunner → Adapters.Flow (real DefinitionPipeline) →
  AgentConversations + Flow.definition`. Covers both result kinds — **edit**
  (applies a new definition) and **explain** (answer-only, no artifact). The LLM
  is stubbed at the client layer.
  """
  use Blackboex.DataCase, async: false
  use Oban.Testing, repo: Blackboex.Repo

  @moduletag :integration
  @moduletag :capture_log

  import Mox

  alias Blackboex.AgentConversations
  alias Blackboex.Agents.Adapters.Flow, as: FlowAdapter
  alias Blackboex.Agents.ChainRunner
  alias Blackboex.Agents.Session
  alias Blackboex.Agents.Topics
  alias Blackboex.ArtifactProposals
  alias Blackboex.FlowAgent
  alias Blackboex.Flows
  alias Blackboex.LLM.CircuitBreaker
  alias Blackboex.LLM.Usage
  alias ReqLLM.StreamChunk
  alias ReqLLM.StreamResponse
  alias ReqLLM.StreamResponse.MetadataHandle

  @minimal_flow %{
    "version" => "1.0",
    "nodes" => [
      %{"id" => "n1", "type" => "start", "position" => %{"x" => 50, "y" => 250}, "data" => %{}},
      %{"id" => "n2", "type" => "end", "position" => %{"x" => 250, "y" => 250}, "data" => %{}}
    ],
    "edges" => [
      %{"id" => "e1", "source" => "n1", "source_port" => 0, "target" => "n2", "target_port" => 0}
    ]
  }

  @usage %{input_tokens: 10, output_tokens: 20, cost_cents: 4}

  setup :set_mox_global

  setup do
    CircuitBreaker.reset(:anthropic)
    :ok
  end

  defp flow_subject(flow) do
    %{
      type: :flow,
      id: flow.id,
      organization_id: flow.organization_id,
      project_id: flow.project_id
    }
  end

  defp running_run(flow, user, attrs \\ %{}) do
    {:ok, conv} = AgentConversations.get_or_create_active_conversation(flow_subject(flow))

    {:ok, run} =
      AgentConversations.create_run(
        Map.merge(
          %{
            conversation_id: conv.id,
            subject_type: :flow,
            subject_id: flow.id,
            organization_id: flow.organization_id,
            project_id: flow.project_id,
            user_id: user.id,
            run_type: :edit,
            trigger_message: "edit it",
            input: %{}
          },
          attrs
        )
      )

    {:ok, _} = AgentConversations.mark_run_running(run)
    {conv, AgentConversations.get_run!(run.id)}
  end

  defp session(run), do: %Session{run_id: run.id, adapter: FlowAdapter}

  defp stream_response(content, usage) do
    {:ok, metadata_handle} = MetadataHandle.start_link(fn -> %{usage: usage} end)

    %StreamResponse{
      stream: [StreamChunk.text(content)],
      metadata_handle: metadata_handle,
      cancel: fn -> :ok end,
      model: nil,
      context: nil
    }
  end

  describe "FlowAgent.start/3" do
    setup [:create_user_and_org]

    test "enqueues the unified Agents.KickoffWorker with flow subject args (generate)",
         %{user: user, org: org} do
      flow = flow_fixture(%{user: user, org: org})
      scope = %{user: %{id: user.id}, organization: %{id: org.id}}

      assert {:ok, %Oban.Job{worker: "Blackboex.Agents.KickoffWorker", args: args}} =
               FlowAgent.start(flow, scope, "  build a hello world flow  ")

      assert args["subject_type"] == "flow"
      assert args["subject_id"] == flow.id
      assert args["run_type"] == "generate"
      assert args["trigger_message"] == "build a hello world flow"
      assert args["adapter"] == "Elixir.Blackboex.Agents.Adapters.Flow"
    end

    test "picks edit when the flow already has a definition", %{user: user, org: org} do
      flow = flow_fixture(%{user: user, org: org})
      {:ok, flow} = Flows.update_definition(flow, @minimal_flow)
      scope = %{user: %{id: user.id}, organization: %{id: org.id}}

      assert {:ok, %Oban.Job{args: args}} = FlowAgent.start(flow, scope, "add a delay")
      assert args["run_type"] == "edit"
    end

    test "rejects empty / invalid / oversized messages", %{user: user, org: org} do
      flow = flow_fixture(%{user: user, org: org})
      scope = %{user: %{id: user.id}, organization: %{id: org.id}}

      assert {:error, :empty_message} = FlowAgent.start(flow, scope, "   ")
      assert {:error, :invalid_message} = FlowAgent.start(flow, scope, nil)

      assert {:error, :message_too_long} =
               FlowAgent.start(flow, scope, String.duplicate("a", 10_001))
    end

    test "rejects flows outside the scope org and missing user", %{user: user, org: org} do
      flow = flow_fixture(%{user: user, org: org})
      other_org = org_fixture(%{user: user})

      assert {:error, :unauthorized} =
               FlowAgent.start(
                 flow,
                 %{user: %{id: user.id}, organization: %{id: other_org.id}},
                 "x"
               )

      assert {:error, :unauthorized} = FlowAgent.start(flow, %{organization: %{id: org.id}}, "x")
      refute_enqueued(worker: Blackboex.Agents.KickoffWorker)
    end

    test "rejects an over-large definition", %{user: user, org: org} do
      huge = %{"version" => "1.0", "blob" => String.duplicate("x", 100_001), "nodes" => []}
      # The adapter's authorize byte-checks the passed struct's definition — no
      # need to persist it (and an oversized real flow may not even validate).
      flow = %{flow_fixture(%{user: user, org: org}) | definition: huge}
      scope = %{user: %{id: user.id}, organization: %{id: org.id}}

      assert {:error, :definition_too_large} = FlowAgent.start(flow, scope, "edit")
    end

    test "second concurrent start returns :agent_busy", %{user: user, org: org} do
      flow = flow_fixture(%{user: user, org: org})
      scope = %{user: %{id: user.id}, organization: %{id: org.id}}

      assert {:ok, %Oban.Job{}} = FlowAgent.start(flow, scope, "first")
      assert {:error, :agent_busy} = FlowAgent.start(flow, scope, "second")
    end
  end

  describe "end-to-end edit path" do
    setup [:create_user_and_org]

    test "start → drain → proposal accepted → definition applied + run completed + broadcast",
         %{user: user, org: org} do
      flow = flow_fixture(%{user: user, org: org})
      scope = %{user: %{id: user.id}, organization: %{id: org.id}}
      test_pid = self()
      canned = "~~~json\n#{Jason.encode!(@minimal_flow)}\n~~~\n\nSummary: initial draft"

      stub(Blackboex.LLM.ClientMock, :stream_text, fn _prompt, _opts ->
        send(test_pid, {:llm_reached, self()})

        receive do
          :release -> :ok
        after
          5_000 -> :ok
        end

        {:ok, stream_response(canned, @usage)}
      end)

      Phoenix.PubSub.subscribe(Blackboex.PubSub, Topics.subject_topic(:flow, flow.id))

      assert {:ok, _job} = FlowAgent.start(flow, scope, "build a hello world flow")
      assert %{success: 1} = Oban.drain_queue(queue: :agents)

      assert_receive {:agent_run_started, %{run_id: run_id, run_type: :generate}}, 2_000
      assert_receive {:llm_reached, llm_pid}, 2_000
      Phoenix.PubSub.subscribe(Blackboex.PubSub, Topics.run_topic(run_id))
      send(llm_pid, :release)

      assert_receive {:agent_run_completed,
                      %{
                        run_id: ^run_id,
                        result: %{kind: :edit, definition: definition, proposal_id: proposal_id}
                      }},
                     5_000

      assert definition["version"] == "1.0"

      proposal = ArtifactProposals.get_proposal(org.id, proposal_id)
      assert proposal.status == "pending"
      assert proposal.payload["definition"]["version"] == "1.0"

      unchanged = Flows.get_flow(org.id, flow.id)
      refute length(unchanged.definition["nodes"] || []) == 2

      assert {:ok, %{flow: accepted_flow}} =
               ArtifactProposals.accept_proposal(org.id, proposal.id, %{user_id: user.id})

      assert length(accepted_flow.definition["nodes"]) == 2

      updated = Flows.get_flow(org.id, flow.id)
      assert length(updated.definition["nodes"]) == 2

      completed = AgentConversations.get_run!(run_id)
      assert completed.status == :completed
      assert completed.output["definition"]["version"] == "1.0"
      assert completed.run_summary =~ "initial draft"
      assert completed.cost_cents == 4

      types = run_id |> AgentConversations.list_events() |> Enum.map(& &1.event_type)
      assert :user_message in types
      assert :completed in types

      assert Repo.get_by!(Usage, operation: "flow_agent", project_id: flow.project_id).cost_cents ==
               4
    end
  end

  describe "end-to-end explain path (answer-only, no artifact)" do
    setup [:create_user_and_org]

    test "explain result completes the run without touching flow.definition",
         %{user: user, org: org} do
      flow = flow_fixture(%{user: user, org: org})
      {:ok, flow} = Flows.update_definition(flow, @minimal_flow)
      scope = %{user: %{id: user.id}, organization: %{id: org.id}}

      answer = "Answer: This flow starts and ends — it is a minimal passthrough."

      stub(Blackboex.LLM.ClientMock, :stream_text, fn _p, _o ->
        {:ok, stream_response(answer, @usage)}
      end)

      Phoenix.PubSub.subscribe(Blackboex.PubSub, Topics.subject_topic(:flow, flow.id))

      assert {:ok, _job} = FlowAgent.start(flow, scope, "what does this flow do?")
      assert %{success: 1} = Oban.drain_queue(queue: :agents)

      assert_receive {:agent_run_started, %{run_id: run_id}}, 2_000
      Phoenix.PubSub.subscribe(Blackboex.PubSub, Topics.run_topic(run_id))

      assert_receive {:agent_run_completed,
                      %{run_id: ^run_id, result: %{kind: :explain, answer: got}}},
                     5_000

      assert got =~ "minimal passthrough"

      # The definition is unchanged — explain applies no artifact.
      assert Flows.get_flow(org.id, flow.id).definition == @minimal_flow

      completed = AgentConversations.get_run!(run_id)
      assert completed.status == :completed
      assert completed.run_summary =~ "minimal passthrough"
      assert completed.output["kind"] == "explain"
      refute Map.has_key?(completed.output, "definition")
    end
  end

  describe "Agents.ChainRunner with the Flow adapter" do
    setup [:create_user_and_org]

    test "no usable content → failed run + :agent_run_failed", %{user: user, org: org} do
      flow = flow_fixture(%{user: user, org: org})
      {_conv, run} = running_run(flow, user, %{run_type: :generate})
      Phoenix.PubSub.subscribe(Blackboex.PubSub, Topics.run_topic(run.id))

      stub(Blackboex.LLM.ClientMock, :stream_text, fn _p, _o ->
        {:ok, stream_response("", @usage)}
      end)

      assert {:error, _reason} = ChainRunner.run_chain(session(run))

      :ok = ChainRunner.handle_chain_failure(session(run), "boom")
      assert AgentConversations.get_run!(run.id).status == :failed
      assert_receive {:agent_run_failed, %{reason: _}}, 500
    end

    test "late edit success does not apply definition after cancellation",
         %{user: user, org: org} do
      flow = flow_fixture(%{user: user, org: org})

      {:ok, flow} =
        Flows.update_definition(flow, %{"version" => "1.0", "nodes" => [], "edges" => []})

      {_conv, run} = running_run(flow, user)
      {:ok, _} = AgentConversations.cancel_run(run)
      Phoenix.PubSub.subscribe(Blackboex.PubSub, Topics.run_topic(run.id))

      :ok =
        ChainRunner.handle_chain_success(session(run), %{
          kind: :edit,
          definition: @minimal_flow,
          summary: "changed",
          input_tokens: 1,
          output_tokens: 1,
          cost_cents: 0
        })

      assert Flows.get_flow(flow.organization_id, flow.id).definition["nodes"] == []
      assert AgentConversations.get_run!(run.id).status == :cancelled
      refute_receive {:agent_run_completed, _}, 100
    end
  end
end
