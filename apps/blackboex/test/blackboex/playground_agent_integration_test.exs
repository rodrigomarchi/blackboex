defmodule Blackboex.PlaygroundAgentIntegrationTest do
  @moduledoc """
  End-to-end characterization of the Playground family on the unified
  `Blackboex.Agents` runtime: `PlaygroundAgent.start/3 → :agents queue →
  Agents.Session → Agents.ChainRunner → Adapters.Playground (real CodePipeline)
  → AgentConversations + Playground.code`. The LLM is stubbed at the client layer.
  """
  use Blackboex.DataCase, async: false
  use Oban.Testing, repo: Blackboex.Repo

  @moduletag :integration
  @moduletag :capture_log

  import Mox

  alias Blackboex.AgentConversations
  alias Blackboex.Agents.Adapters.Playground, as: PlaygroundAdapter
  alias Blackboex.Agents.ChainRunner
  alias Blackboex.Agents.Session
  alias Blackboex.Agents.Topics
  alias Blackboex.ArtifactProposals
  alias Blackboex.LLM.Usage
  alias Blackboex.PlaygroundAgent
  alias Blackboex.Playgrounds
  alias ReqLLM.StreamChunk
  alias ReqLLM.StreamResponse
  alias ReqLLM.StreamResponse.MetadataHandle

  setup :set_mox_global

  defp playground_subject(pg) do
    %{
      type: :playground,
      id: pg.id,
      organization_id: pg.organization_id,
      project_id: pg.project_id
    }
  end

  # Builds a running playground-subject run via the unified facade (public API).
  defp running_run(pg, user, attrs \\ %{}) do
    {:ok, conv} = AgentConversations.get_or_create_active_conversation(playground_subject(pg))

    {:ok, run} =
      AgentConversations.create_run(
        Map.merge(
          %{
            conversation_id: conv.id,
            subject_type: :playground,
            subject_id: pg.id,
            organization_id: pg.organization_id,
            project_id: pg.project_id,
            user_id: user.id,
            run_type: :edit,
            trigger_message: "edit it",
            input: %{"code_before" => pg.code || ""}
          },
          attrs
        )
      )

    {:ok, _} = AgentConversations.mark_run_running(run)
    {conv, AgentConversations.get_run!(run.id)}
  end

  defp session(run), do: %Session{run_id: run.id, adapter: PlaygroundAdapter}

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

  describe "PlaygroundAgent.start/3" do
    setup [:create_user_and_org]

    test "enqueues the unified Agents.KickoffWorker with playground subject args (edit)",
         %{user: user, org: org} do
      pg = playground_fixture(%{user: user, org: org})
      {:ok, pg} = Playgrounds.update_playground(pg, %{code: "x = 1"})
      scope = %{user: user, organization: org}

      assert {:ok, %Oban.Job{worker: "Blackboex.Agents.KickoffWorker", args: args}} =
               PlaygroundAgent.start(pg, scope, "  refactor  ")

      assert args["subject_type"] == "playground"
      assert args["subject_id"] == pg.id
      assert args["run_type"] == "edit"
      assert args["trigger_message"] == "refactor"
      assert args["input"]["code_before"] == "x = 1"
      assert args["adapter"] == "Elixir.Blackboex.Agents.Adapters.Playground"
    end

    test "picks generate when the playground code is empty", %{user: user, org: org} do
      pg = playground_fixture(%{user: user, org: org})
      scope = %{user: user, organization: org}

      assert {:ok, %Oban.Job{args: args}} = PlaygroundAgent.start(pg, scope, "write something")
      assert args["run_type"] == "generate"
    end

    test "rejects empty / invalid / oversized messages", %{user: user, org: org} do
      pg = playground_fixture(%{user: user, org: org})
      scope = %{user: user, organization: org}

      assert {:error, :empty_message} = PlaygroundAgent.start(pg, scope, "   ")
      assert {:error, :invalid_message} = PlaygroundAgent.start(pg, scope, nil)

      assert {:error, :message_too_long} =
               PlaygroundAgent.start(pg, scope, String.duplicate("a", 10_001))
    end

    test "rejects playgrounds outside the scope org and missing user", %{user: user, org: org} do
      pg = playground_fixture(%{user: user, org: org})
      other_org = org_fixture(%{user: user})

      assert {:error, :unauthorized} =
               PlaygroundAgent.start(pg, %{user: user, organization: other_org}, "edit")

      assert {:error, :unauthorized} = PlaygroundAgent.start(pg, %{organization: org}, "edit")
      refute_enqueued(worker: Blackboex.Agents.KickoffWorker)
    end

    test "second concurrent start returns :agent_busy", %{user: user, org: org} do
      pg = playground_fixture(%{user: user, org: org})
      scope = %{user: user, organization: org}

      assert {:ok, %Oban.Job{}} = PlaygroundAgent.start(pg, scope, "first")
      assert {:error, :agent_busy} = PlaygroundAgent.start(pg, scope, "second")
    end
  end

  describe "end-to-end happy path" do
    setup [:create_user_and_org]

    test "start → drain → proposal accepted → code applied + run completed + broadcast", %{
      user: user,
      org: org
    } do
      pg = playground_fixture(%{user: user, org: org})
      {:ok, pg} = Playgrounds.update_playground(pg, %{code: "x = 1\nx"})
      scope = %{user: user, organization: org}
      test_pid = self()

      canned = """
      Sure:
      ```elixir
      x = 1
      y = 2
      IO.puts(x + y)
      ```
      Summary: sums x and y
      """

      stub(Blackboex.LLM.ClientMock, :stream_text, fn _prompt, _opts ->
        send(test_pid, {:llm_reached, self()})

        receive do
          :release -> :ok
        after
          5_000 -> :ok
        end

        {:ok, stream_response(canned, %{input_tokens: 30, output_tokens: 40, cost_cents: 11})}
      end)

      Phoenix.PubSub.subscribe(Blackboex.PubSub, Topics.subject_topic(:playground, pg.id))

      assert {:ok, _job} = PlaygroundAgent.start(pg, scope, "add y")
      assert %{success: 1} = Oban.drain_queue(queue: :agents)

      assert_receive {:agent_run_started, %{run_id: run_id, run_type: :edit}}, 2_000
      assert_receive {:llm_reached, llm_pid}, 2_000
      Phoenix.PubSub.subscribe(Blackboex.PubSub, Topics.run_topic(run_id))
      send(llm_pid, :release)

      assert_receive {:agent_run_completed,
                      %{run_id: ^run_id, result: %{code: code, proposal_id: proposal_id}}},
                     5_000

      assert code =~ "IO.puts(x + y)"

      proposal = ArtifactProposals.get_proposal(org.id, proposal_id)
      assert proposal.status == "pending"
      assert proposal.payload["code"] =~ "IO.puts(x + y)"

      unchanged_pg = Playgrounds.get_playground(pg.project_id, pg.id)
      assert unchanged_pg.code == "x = 1\nx"

      assert {:ok, %{playground: accepted_pg}} =
               ArtifactProposals.accept_proposal(org.id, proposal.id, %{user_id: user.id})

      assert accepted_pg.code =~ "IO.puts(x + y)"

      updated_pg = Playgrounds.get_playground(pg.project_id, pg.id)
      assert updated_pg.code =~ "IO.puts(x + y)"

      [snapshot] = Playgrounds.list_executions(pg.id)
      assert snapshot.status == "ai_snapshot"
      assert snapshot.code_snapshot == "x = 1\nx"

      completed = AgentConversations.get_run!(run_id)
      assert completed.status == :completed
      assert completed.output["code"] =~ "IO.puts(x + y)"
      assert completed.run_summary == "sums x and y"
      assert completed.cost_cents == 11

      types = run_id |> AgentConversations.list_events() |> Enum.map(& &1.event_type)
      assert :user_message in types
      assert :completed in types

      assert Repo.get_by!(Usage, operation: "playground_agent", project_id: pg.project_id).cost_cents ==
               11
    end
  end

  describe "Agents.ChainRunner with the Playground adapter" do
    setup [:create_user_and_org]

    test "no code block → failed run + :agent_run_failed", %{user: user, org: org} do
      pg = playground_fixture(%{user: user, org: org})
      {_conv, run} = running_run(pg, user, %{run_type: :generate, input: %{"code_before" => ""}})
      Phoenix.PubSub.subscribe(Blackboex.PubSub, Topics.run_topic(run.id))

      stub(Blackboex.LLM.ClientMock, :stream_text, fn _p, _o ->
        {:ok,
         stream_response("only prose, no fence", %{
           input_tokens: 1,
           output_tokens: 1,
           cost_cents: 0
         })}
      end)

      assert {:error, reason} = ChainRunner.run_chain(session(run))
      assert reason =~ "code block"

      :ok = ChainRunner.handle_chain_failure(session(run), reason)

      assert AgentConversations.get_run!(run.id).status == :failed
      assert_receive {:agent_run_failed, %{reason: r}}, 500
      assert r =~ "code block"
    end

    test "late success does not apply code after cancellation", %{user: user, org: org} do
      pg = playground_fixture(%{user: user, org: org})
      {:ok, pg} = Playgrounds.update_playground(pg, %{code: "IO.puts(:original)"})
      {_conv, run} = running_run(pg, user)
      {:ok, _} = AgentConversations.cancel_run(run)
      Phoenix.PubSub.subscribe(Blackboex.PubSub, Topics.run_topic(run.id))

      :ok =
        ChainRunner.handle_chain_success(session(run), %{
          code: "IO.puts(:changed)",
          summary: "changed",
          input_tokens: 1,
          output_tokens: 1,
          cost_cents: 0
        })

      assert Playgrounds.get_playground(pg.project_id, pg.id).code == "IO.puts(:original)"
      assert AgentConversations.get_run!(run.id).status == :cancelled
      refute_receive {:agent_run_completed, _}, 100
    end

    test "apply_result failure surfaces a generic user-facing error", %{user: user, org: org} do
      pg = playground_fixture(%{user: user, org: org})
      {_conv, run} = running_run(pg, user)
      Phoenix.PubSub.subscribe(Blackboex.PubSub, Topics.run_topic(run.id))

      :ok =
        ChainRunner.handle_chain_success(session(run), %{
          code: String.duplicate("x", 1_048_577),
          summary: "too large",
          input_tokens: 1,
          output_tokens: 1,
          cost_cents: 0
        })

      failed = AgentConversations.get_run!(run.id)
      assert failed.status == :failed
      assert failed.error_message == "Failed to apply the generated result."
      assert_receive {:agent_run_failed, %{reason: "Failed to apply the generated result."}}, 500
    end
  end

  describe "Agents.Session timeout" do
    setup [:create_user_and_org]

    test "kills the async task after timeout", %{user: user, org: org} do
      pg = playground_fixture(%{user: user, org: org})
      {_conv, run} = running_run(pg, user)
      parent = self()

      stub(Blackboex.LLM.ClientMock, :stream_text, fn _p, _o ->
        send(parent, {:llm_called, self()})
        Process.sleep(:infinity)
      end)

      {:ok, pid} = Session.start(%{run_id: run.id, adapter: PlaygroundAdapter})
      session_ref = Process.monitor(pid)

      task_pid =
        receive do
          {:llm_called, task_pid} -> task_pid
        after
          5_000 -> flunk("expected blocking LLM task to start")
        end

      task_ref = Process.monitor(task_pid)

      try do
        send(pid, :task_timeout)
        assert_receive {:DOWN, ^session_ref, :process, ^pid, :normal}, 5_000
        assert_receive {:DOWN, ^task_ref, :process, ^task_pid, :killed}, 2_000
      after
        Process.demonitor(task_ref, [:flush])
        if Process.alive?(task_pid), do: Process.exit(task_pid, :kill)
      end
    end
  end
end
