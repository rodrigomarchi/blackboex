defmodule Blackboex.AgentConversationsTest do
  @moduledoc """
  Contract tests for the unified `Blackboex.AgentConversations` facade — the
  union of the five per-family facades, parameterized by subject. Mirrors the
  behavior the old facades guaranteed (one active conversation per subject,
  sequence assignment under a run lock, terminal-state handling, stats).
  """
  use Blackboex.DataCase, async: true

  alias Blackboex.AgentConversations
  alias Blackboex.AgentConversations.AgentRun

  setup [:create_user_and_org]

  setup %{user: user, org: org} do
    api = api_fixture(%{user: user, org: org})
    %{api: api, subject: subject_for(api)}
  end

  defp subject_for(api) do
    %{
      type: :api,
      id: api.id,
      organization_id: api.organization_id,
      project_id: api.project_id
    }
  end

  defp run_attrs(conv, user, extra \\ %{}) do
    Map.merge(
      %{
        conversation_id: conv.id,
        subject_type: conv.subject_type,
        subject_id: conv.subject_id,
        organization_id: conv.organization_id,
        project_id: conv.project_id,
        user_id: user.id,
        run_type: :generate
      },
      extra
    )
  end

  defp create_conversation_run(%{subject: subject, user: user}) do
    {:ok, conv} = AgentConversations.get_or_create_active_conversation(subject)
    {:ok, run} = AgentConversations.create_run(run_attrs(conv, user))
    %{conv: conv, run: run}
  end

  describe "get_or_create_active_conversation/1" do
    test "creates a new active conversation when none exists", %{subject: subject} do
      assert {:ok, conv} = AgentConversations.get_or_create_active_conversation(subject)
      assert conv.subject_type == :api
      assert conv.subject_id == subject.id
      assert conv.status == :active
    end

    test "is idempotent — returns the existing active conversation", %{subject: subject} do
      assert {:ok, first} = AgentConversations.get_or_create_active_conversation(subject)
      assert {:ok, second} = AgentConversations.get_or_create_active_conversation(subject)
      assert first.id == second.id
    end

    test "TOCTOU: concurrent creates converge to a single active conversation", %{
      subject: subject
    } do
      results =
        1..8
        |> Task.async_stream(
          fn _ -> AgentConversations.get_or_create_active_conversation(subject) end,
          max_concurrency: 8
        )
        |> Enum.map(fn {:ok, res} -> res end)

      assert Enum.all?(results, &match?({:ok, _}, &1))
      ids = results |> Enum.map(fn {:ok, c} -> c.id end) |> Enum.uniq()
      assert length(ids) == 1
    end
  end

  describe "start_new_conversation/1 and archive" do
    test "archives the active conversation and creates a fresh one", %{subject: subject} do
      {:ok, first} = AgentConversations.get_or_create_active_conversation(subject)
      assert {:ok, second} = AgentConversations.start_new_conversation(subject)

      refute first.id == second.id
      assert AgentConversations.get_conversation(first.id).status == :archived
      assert second.status == :active
      assert AgentConversations.get_active_conversation(subject).id == second.id
    end
  end

  describe "create_run/1" do
    setup %{subject: subject} do
      {:ok, conv} = AgentConversations.get_or_create_active_conversation(subject)
      %{conv: conv}
    end

    test "creates a run with valid attrs", %{conv: conv, user: user} do
      assert {:ok, run} = AgentConversations.create_run(run_attrs(conv, user))
      assert run.status == :pending
      assert run.run_type == :generate
    end

    test "rejects an invalid run_type", %{conv: conv, user: user} do
      assert {:error, cs} =
               AgentConversations.create_run(run_attrs(conv, user, %{run_type: :bogus}))

      assert errors_on(cs)[:run_type]
    end
  end

  describe "run lifecycle" do
    setup :create_conversation_run

    test "mark_run_running sets status + started_at", %{run: run} do
      assert {:ok, running} = AgentConversations.mark_run_running(run)
      assert running.status == :running
      assert %DateTime{} = running.started_at
    end

    test "complete_run sets completed status, output, duration", %{run: run} do
      {:ok, running} = AgentConversations.mark_run_running(run)

      assert {:ok, done} =
               AgentConversations.complete_run(running, %{
                 run_summary: "done",
                 output: %{"final" => "x"},
                 input_tokens: 10,
                 output_tokens: 20
               })

      assert done.status == :completed
      assert done.run_summary == "done"
      assert is_integer(done.duration_ms)
    end

    test "execute run lifecycle advances the approved artifact plan", %{
      api: api,
      conv: conv,
      user: user
    } do
      project = Repo.get!(Blackboex.Projects.Project, api.project_id)
      plan = approved_plan_fixture(%{user: user, project: project, api: api})

      {:ok, run} =
        AgentConversations.create_run(
          run_attrs(conv, user, %{
            run_type: :edit,
            input: %{"approved_plan_id" => plan.id}
          })
        )

      assert {:ok, running} = AgentConversations.mark_run_running(run)
      assert Blackboex.Plans.get_plan!(plan.id).status == "running"

      assert {:ok, completed} = AgentConversations.complete_run(running, %{})
      assert completed.status == :completed
      assert Blackboex.Plans.get_plan!(plan.id).status == "done"
    end

    test "fail_run sets failed status + error", %{run: run} do
      assert {:ok, failed} = AgentConversations.fail_run(run, "boom")
      assert failed.status == :failed
      assert failed.error_message == "boom"
    end

    test "cancel_run cancels a running run and appends a canceled event", %{run: run} do
      {:ok, running} = AgentConversations.mark_run_running(run)
      assert {:ok, canceled} = AgentConversations.cancel_run(running)
      assert canceled.status == :cancelled

      types = canceled.id |> AgentConversations.list_events() |> Enum.map(& &1.event_type)
      assert :canceled in types
    end

    test "cancel_run is idempotent for an already-cancelled run", %{run: run} do
      {:ok, running} = AgentConversations.mark_run_running(run)
      {:ok, canceled} = AgentConversations.cancel_run(running)
      assert {:ok, again} = AgentConversations.cancel_run(canceled)
      assert again.status == :cancelled
    end

    test "cancel_run refuses a completed run", %{run: run} do
      {:ok, running} = AgentConversations.mark_run_running(run)
      {:ok, completed} = AgentConversations.complete_run(running, %{})
      assert {:error, :terminal_run} = AgentConversations.cancel_run(completed)
    end

    test "list_stale_runs finds running runs older than the window; touch_run refreshes",
         %{run: run} do
      {:ok, _running} = AgentConversations.mark_run_running(run)

      # Backdate updated_at past the window so the run is unambiguously stale.
      old = DateTime.add(DateTime.utc_now(), -300_000, :millisecond)

      Blackboex.Repo.update_all(
        Ecto.Query.from(r in AgentRun, where: r.id == ^run.id),
        set: [updated_at: old]
      )

      stale_ids = AgentConversations.list_stale_runs(120_000) |> Enum.map(& &1.id)
      assert run.id in stale_ids

      # touch_run refreshes updated_at, so it is no longer stale.
      assert :ok = AgentConversations.touch_run(run.id)
      refute run.id in (AgentConversations.list_stale_runs(120_000) |> Enum.map(& &1.id))
    end
  end

  describe "append_event/2 and sequencing" do
    setup :create_conversation_run

    test "auto-increments sequence starting at 0", %{run: run} do
      assert {:ok, e0} =
               AgentConversations.append_event(run, %{event_type: :user_message, content: "a"})

      assert {:ok, e1} =
               AgentConversations.append_event(run, %{
                 event_type: :assistant_message,
                 content: "b"
               })

      assert e0.sequence == 0
      assert e1.sequence == 1
    end

    test "concurrent appends get contiguous unique sequences", %{run: run} do
      1..10
      |> Task.async_stream(
        fn i ->
          AgentConversations.append_event(run, %{event_type: :user_message, content: "m#{i}"})
        end,
        max_concurrency: 10
      )
      |> Stream.run()

      sequences = run.id |> AgentConversations.list_events() |> Enum.map(& &1.sequence)
      assert Enum.sort(sequences) == Enum.to_list(0..9)
    end

    test "persists rich tool fields", %{run: run} do
      assert {:ok, ev} =
               AgentConversations.append_event(run, %{
                 event_type: :tool_result,
                 role: :tool,
                 tool_name: "compile_code",
                 tool_success: true,
                 tool_input: %{"x" => 1},
                 tool_output: %{"ok" => true}
               })

      assert ev.tool_name == "compile_code"
      assert ev.tool_success == true
      assert ev.role == :tool
    end
  end

  describe "increment_conversation_stats/2" do
    test "increments denormalized counters", %{subject: subject} do
      {:ok, conv} = AgentConversations.get_or_create_active_conversation(subject)

      AgentConversations.increment_conversation_stats(conv,
        total_runs: 1,
        total_events: 2,
        total_input_tokens: 100
      )

      reloaded = AgentConversations.get_conversation(conv.id)
      assert reloaded.total_runs == 1
      assert reloaded.total_events == 2
      assert reloaded.total_input_tokens == 100
    end
  end

  describe "list_events / thread_history" do
    setup :create_conversation_run

    test "thread_history returns user/assistant pairs from the active conversation",
         %{subject: subject, run: run} do
      {:ok, _} = AgentConversations.append_event(run, %{event_type: :user_message, content: "hi"})
      {:ok, _} = AgentConversations.append_event(run, %{event_type: :completed, content: "done"})

      assert [%{role: "user", content: "hi"}, %{role: "assistant", content: "done"}] =
               AgentConversations.thread_history(subject)
    end

    test "thread_history says that a request was stopped or failed", ctx do
      %{subject: subject, run: run} = ctx

      for {type, text} <- [user_message: "one", failed: "x", user_message: "two", canceled: "y"],
          do: AgentConversations.append_event(run, %{event_type: type, content: text})

      assert [
               %{role: "user", content: "one"},
               %{role: "assistant", content: "(This request failed" <> _},
               %{role: "user", content: "two"},
               %{role: "assistant", content: "(The user stopped" <> _}
             ] = AgentConversations.thread_history(subject)
    end

    test "thread_history has the last messages, and not the first ones", ctx do
      %{subject: subject, run: run} = ctx

      for number <- 1..6 do
        for {type, text} <- [
              user_message: "ask #{number}",
              tool_call: "x",
              completed: "#{number}"
            ],
            do: AgentConversations.append_event(run, %{event_type: type, content: text})
      end

      assert [%{content: "ask 6"}, %{content: "6"}] =
               AgentConversations.thread_history(subject, limit: 2)

      assert ["5", "ask 6", "6"] =
               subject
               |> AgentConversations.list_active_conversation_events(
                 limit: 3,
                 types: [:user_message, :completed]
               )
               |> Enum.map(& &1.content)
    end

    test "thread_history says that the change was rejected", %{subject: subject, run: run} do
      for {type, text} <- [
            user_message: "one",
            completed: "done",
            status_change: "proposal_rejected",
            user_message: "two",
            status_change: "proposal_accepted"
          ],
          do: AgentConversations.append_event(run, %{event_type: type, content: text})

      assert ["one", "done", "(The user rejected" <> _, "two"] =
               subject |> AgentConversations.thread_history() |> Enum.map(& &1.content)
    end

    test "a discarded plan is part of the conversation", %{subject: subject, run: run} do
      AgentConversations.append_event(run, %{event_type: :user_message, content: "one"})
      plan = plan_fixture(%{subject: subject, run_id: run.id})

      assert :ok = Blackboex.Plans.discard_plan(plan.id)

      assert ["one", "(The user discarded" <> _] =
               subject |> AgentConversations.thread_history() |> Enum.map(& &1.content)
    end

    test "thread_history is empty when there is no active conversation", %{user: user, org: org} do
      other = api_fixture(%{user: user, org: org})
      assert AgentConversations.thread_history(subject_for(other)) == []
    end

    test "list_runs returns runs for the conversation", %{conv: conv, run: run} do
      ids = conv.id |> AgentConversations.list_runs() |> Enum.map(& &1.id)
      assert run.id in ids
    end
  end

  test "agent_run_fixture/1 builds a valid run", %{user: user, org: org} do
    run = agent_run_fixture(%{user: user, org: org})
    assert %AgentRun{} = run
    assert run.status == :pending
  end
end
