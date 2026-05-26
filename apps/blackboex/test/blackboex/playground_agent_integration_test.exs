defmodule Blackboex.PlaygroundAgentIntegrationTest do
  use Blackboex.DataCase, async: false
  use Oban.Testing, repo: Blackboex.Repo

  @moduletag :integration

  import Mox

  alias Blackboex.LLM.Usage
  alias Blackboex.PlaygroundAgent.ChainRunner
  alias Blackboex.PlaygroundAgent.Session
  alias Blackboex.PlaygroundConversations
  alias Blackboex.Playgrounds
  alias ReqLLM.StreamChunk
  alias ReqLLM.StreamResponse
  alias ReqLLM.StreamResponse.MetadataHandle

  setup :verify_on_exit!

  defp build_session_state(playground, user, conversation, run, opts) do
    %Session{
      run_id: run.id,
      playground_id: playground.id,
      conversation_id: conversation.id,
      organization_id: playground.organization_id,
      project_id: playground.project_id,
      user_id: user.id,
      run_type: opts[:run_type] || :edit,
      trigger_message: opts[:trigger_message] || "add a line",
      code_before: opts[:code_before] || playground.code || ""
    }
  end

  describe "end-to-end edit via ChainRunner" do
    setup [:create_user_and_org]

    test "mock LLM → code applied to playground + snapshot + event + broadcast",
         %{user: user, org: org} do
      pg = playground_fixture(%{user: user, org: org})
      {:ok, pg} = Playgrounds.update_playground(pg, %{code: "x = 1\nx"})

      {:ok, conversation} =
        PlaygroundConversations.get_or_create_active_conversation(pg.id, org.id, pg.project_id)

      {:ok, run} =
        PlaygroundConversations.create_run(%{
          conversation_id: conversation.id,
          playground_id: pg.id,
          organization_id: org.id,
          user_id: user.id,
          run_type: "edit",
          trigger_message: "add y",
          code_before: pg.code
        })

      {:ok, _} =
        PlaygroundConversations.append_event(run, %{
          event_type: "user_message",
          content: "add y"
        })

      {:ok, _} = PlaygroundConversations.mark_run_running(run)
      run = PlaygroundConversations.get_run!(run.id)

      Phoenix.PubSub.subscribe(Blackboex.PubSub, "playground_agent:run:#{run.id}")

      canned = """
      Sure, let's add:
      ```elixir
      x = 1
      y = 2
      IO.puts(x + y)
      ```
      Summary: sums x and y
      """

      expect(Blackboex.LLM.ClientMock, :stream_text, fn _prompt, _opts ->
        {:ok, stream_response(canned, %{input_tokens: 30, output_tokens: 40, cost_cents: 11})}
      end)

      state = build_session_state(pg, user, conversation, run, trigger_message: "add y")

      assert {:ok, result} = ChainRunner.run_chain(state)
      assert result.code =~ "IO.puts(x + y)"
      assert result.summary == "sums x and y"
      assert result.cost_cents == 11

      :ok = ChainRunner.handle_chain_success(state, result)

      updated_pg = Playgrounds.get_playground(pg.project_id, pg.id)
      assert updated_pg.code =~ "IO.puts(x + y)"

      [snapshot] = Playgrounds.list_executions(pg.id)
      assert snapshot.status == "ai_snapshot"
      assert snapshot.code_snapshot == "x = 1\nx"

      completed = PlaygroundConversations.get_run!(run.id)
      assert completed.status == "completed"
      assert completed.code_after =~ "IO.puts(x + y)"
      assert completed.run_summary == "sums x and y"
      assert completed.cost_cents == 11

      conversation = PlaygroundConversations.get_conversation(conversation.id)
      assert conversation.total_cost_cents == 11

      usage = Repo.get_by!(Usage, operation: "playground_agent", project_id: pg.project_id)
      assert usage.cost_cents == 11

      events = PlaygroundConversations.list_events(run.id)
      assert Enum.any?(events, &(&1.event_type == "user_message"))
      assert Enum.any?(events, &(&1.event_type == "completed"))

      assert_receive {:run_completed, %{code: code, summary: "sums x and y"}}, 500
      assert code =~ "IO.puts(x + y)"
    end

    test "LLM response without code block → failed run + :run_failed broadcast",
         %{user: user, org: org} do
      pg = playground_fixture(%{user: user, org: org})

      {:ok, conversation} =
        PlaygroundConversations.get_or_create_active_conversation(pg.id, org.id, pg.project_id)

      {:ok, run} =
        PlaygroundConversations.create_run(%{
          conversation_id: conversation.id,
          playground_id: pg.id,
          organization_id: org.id,
          user_id: user.id,
          run_type: "generate",
          trigger_message: "do something",
          code_before: ""
        })

      {:ok, _} = PlaygroundConversations.mark_run_running(run)
      run = PlaygroundConversations.get_run!(run.id)

      Phoenix.PubSub.subscribe(Blackboex.PubSub, "playground_agent:run:#{run.id}")

      expect(Blackboex.LLM.ClientMock, :stream_text, fn _prompt, _opts ->
        {:ok, Stream.map(["only prose without fence"], & &1)}
      end)

      state = build_session_state(pg, user, conversation, run, run_type: :generate)

      assert {:error, reason} = ChainRunner.run_chain(state)
      assert reason =~ "code block"

      :ok = ChainRunner.handle_chain_failure(state, reason)

      failed = PlaygroundConversations.get_run!(run.id)
      assert failed.status == "failed"
      assert failed.error_message =~ "code block"

      assert_receive {:run_failed, %{reason: r}}, 500
      assert r =~ "code block"
    end

    test "late ChainRunner success does not apply code after cancellation",
         %{user: user, org: org} do
      pg = playground_fixture(%{user: user, org: org})
      {:ok, pg} = Playgrounds.update_playground(pg, %{code: "IO.puts(:original)"})

      {:ok, conversation} =
        PlaygroundConversations.get_or_create_active_conversation(pg.id, org.id, pg.project_id)

      {:ok, run} =
        PlaygroundConversations.create_run(%{
          conversation_id: conversation.id,
          playground_id: pg.id,
          organization_id: org.id,
          user_id: user.id,
          run_type: "edit",
          trigger_message: "change it",
          code_before: pg.code
        })

      {:ok, running} = PlaygroundConversations.mark_run_running(run)
      {:ok, _canceled} = PlaygroundConversations.cancel_run(running)

      Phoenix.PubSub.subscribe(Blackboex.PubSub, "playground_agent:run:#{run.id}")

      state = build_session_state(pg, user, conversation, run, trigger_message: "change it")

      result = %{
        code: "IO.puts(:changed)",
        summary: "changed",
        input_tokens: 10,
        output_tokens: 20,
        cost_cents: 1
      }

      :ok = ChainRunner.handle_chain_success(state, result)

      updated_pg = Playgrounds.get_playground(pg.project_id, pg.id)
      assert updated_pg.code == "IO.puts(:original)"

      canceled = PlaygroundConversations.get_run!(run.id)
      assert canceled.status == "canceled"
      assert canceled.code_after == nil

      assert Playgrounds.list_executions(pg.id) == []
      refute_receive {:run_completed, _payload}, 100
    end

    test "record_ai_edit failure uses a generic user-facing error",
         %{user: user, org: org} do
      pg = playground_fixture(%{user: user, org: org})

      {:ok, conversation} =
        PlaygroundConversations.get_or_create_active_conversation(pg.id, org.id, pg.project_id)

      {:ok, run} =
        PlaygroundConversations.create_run(%{
          conversation_id: conversation.id,
          playground_id: pg.id,
          organization_id: org.id,
          user_id: user.id,
          run_type: "edit",
          trigger_message: "make huge",
          code_before: pg.code || ""
        })

      {:ok, _running} = PlaygroundConversations.mark_run_running(run)
      Phoenix.PubSub.subscribe(Blackboex.PubSub, "playground_agent:run:#{run.id}")

      state = build_session_state(pg, user, conversation, run, trigger_message: "make huge")

      :ok =
        ChainRunner.handle_chain_success(state, %{
          code: String.duplicate("x", 262_145),
          summary: "too large",
          input_tokens: 1,
          output_tokens: 1,
          cost_cents: 0
        })

      failed = PlaygroundConversations.get_run!(run.id)
      assert failed.status == "failed"
      assert failed.error_message == "Failed to apply generated code."
      refute failed.error_message =~ "#Ecto.Changeset"
      assert_receive {:run_failed, %{reason: "Failed to apply generated code."}}, 500
    end
  end

  defp stream_response(content, usage) do
    {:ok, metadata_handle} =
      MetadataHandle.start_link(fn ->
        %{usage: usage}
      end)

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

    test "enqueues Oban job with correct args for edit", %{user: user, org: org} do
      pg = playground_fixture(%{user: user, org: org})
      {:ok, pg} = Playgrounds.update_playground(pg, %{code: "x = 1"})

      scope = %{user: user, organization: org}

      assert {:ok, %Oban.Job{worker: "Blackboex.PlaygroundAgent.KickoffWorker", args: args}} =
               Blackboex.PlaygroundAgent.start(pg, scope, "  refactor  ")

      assert args["playground_id"] == pg.id
      assert args["run_type"] == "edit"
      assert args["code_before"] == "x = 1"
      assert args["trigger_message"] == "refactor"
    end

    test "picks :generate run type when playground code is empty",
         %{user: user, org: org} do
      pg = playground_fixture(%{user: user, org: org})
      scope = %{user: user, organization: org}

      assert {:ok, %Oban.Job{args: args}} =
               Blackboex.PlaygroundAgent.start(pg, scope, "write something")

      assert args["run_type"] == "generate"
    end

    test "rejects empty messages without enqueuing", %{user: user, org: org} do
      pg = playground_fixture(%{user: user, org: org})
      scope = %{user: user, organization: org}

      assert {:error, :empty_message} =
               Blackboex.PlaygroundAgent.start(pg, scope, "   ")
    end

    test "rejects non-binary messages with a stable error", %{user: user, org: org} do
      pg = playground_fixture(%{user: user, org: org})
      scope = %{user: user, organization: org}

      assert {:error, :invalid_message} =
               Blackboex.PlaygroundAgent.start(pg, scope, nil)
    end

    test "rejects messages above the shared limit", %{user: user, org: org} do
      pg = playground_fixture(%{user: user, org: org})
      scope = %{user: user, organization: org}

      assert {:error, :message_too_long} =
               Blackboex.PlaygroundAgent.start(pg, scope, String.duplicate("a", 10_001))
    end

    test "rejects playgrounds outside the scope organization", %{user: user, org: org} do
      pg = playground_fixture(%{user: user, org: org})
      other_org = org_fixture(%{user: user})
      scope = %{user: user, organization: other_org}

      assert {:error, :unauthorized} =
               Blackboex.PlaygroundAgent.start(pg, scope, "edit")
    end

    test "rejects missing user without enqueueing", %{user: user, org: org} do
      pg = playground_fixture(%{user: user, org: org})

      assert {:error, :unauthorized} =
               Blackboex.PlaygroundAgent.start(pg, %{organization: org}, "edit")

      refute_enqueued(worker: Blackboex.PlaygroundAgent.KickoffWorker)
    end

    test "second concurrent start returns :agent_busy", %{user: user, org: org} do
      pg = playground_fixture(%{user: user, org: org})
      scope = %{user: user, organization: org}

      assert {:ok, %Oban.Job{}} = Blackboex.PlaygroundAgent.start(pg, scope, "first")
      assert {:error, :agent_busy} = Blackboex.PlaygroundAgent.start(pg, scope, "second")
    end
  end

  describe "PlaygroundAgent.Session lifecycle" do
    setup [:create_user_and_org]

    test "kills the async task process after timeout", %{user: user, org: org} do
      Mox.set_mox_global()

      pg = playground_fixture(%{user: user, org: org})
      conv = playground_conversation_fixture(%{playground: pg})
      run = playground_run_fixture(%{conversation: conv, playground: pg, user: user})
      parent = self()

      Mox.stub(Blackboex.LLM.ClientMock, :stream_text, fn _prompt, _opts ->
        send(parent, {:llm_called, self()})
        Process.sleep(:infinity)
      end)

      Mox.stub(Blackboex.LLM.ClientMock, :generate_text, fn _prompt, _opts ->
        send(parent, {:llm_called, self()})
        Process.sleep(:infinity)
      end)

      opts = %{
        run_id: run.id,
        playground_id: pg.id,
        conversation_id: conv.id,
        organization_id: org.id,
        project_id: pg.project_id,
        user_id: user.id,
        run_type: :edit,
        trigger_message: "edit it",
        code_before: pg.code || ""
      }

      {:ok, pid} = Session.start(opts)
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
