defmodule Blackboex.ProjectConversationsTest do
  use Blackboex.DataCase, async: true

  @moduletag :unit

  alias Blackboex.ProjectConversations
  alias Blackboex.ProjectConversations.ProjectConversation
  alias Blackboex.ProjectConversations.ProjectEvent
  alias Ecto.Adapters.SQL.Sandbox

  setup [:create_user_and_org]

  describe "get_or_create_active_conversation/2" do
    test "concurrent callers return the same active conversation", %{user: user, org: org} do
      project = project_fixture(%{user: user, org: org})
      parent = self()

      results =
        1..8
        |> Task.async_stream(
          fn _ ->
            Sandbox.allow(Blackboex.Repo, parent, self())
            ProjectConversations.get_or_create_active_conversation(project.id, org.id)
          end,
          max_concurrency: 8,
          timeout: 5_000
        )
        |> Enum.map(fn {:ok, result} -> result end)

      assert Enum.all?(results, &match?({:ok, %ProjectConversation{}}, &1))
      ids = for {:ok, conversation} <- results, do: conversation.id
      assert length(Enum.uniq(ids)) == 1
    end
  end

  describe "append_event/2" do
    test "concurrent appends auto-assign contiguous unique sequence numbers", %{
      user: user,
      org: org
    } do
      project = project_fixture(%{user: user, org: org})
      conversation = project_conversation_fixture(%{project: project})
      run = project_run_fixture(%{conversation: conversation, user: user})
      parent = self()

      results =
        1..12
        |> Task.async_stream(
          fn index ->
            Sandbox.allow(Blackboex.Repo, parent, self())

            ProjectConversations.append_event(run, %{
              event_type: "user_message",
              content: "event #{index}"
            })
          end,
          max_concurrency: 12,
          timeout: 5_000
        )
        |> Enum.map(fn {:ok, result} -> result end)

      assert Enum.all?(results, &match?({:ok, %ProjectEvent{}}, &1))

      sequences =
        run.id
        |> ProjectConversations.list_events()
        |> Enum.map(& &1.sequence)

      assert sequences == Enum.to_list(0..11)
      assert Map.fetch!(Repo.reload!(run), :event_count) == 12
    end

    test "caller-supplied sequence is ignored under the run lock", %{
      user: user,
      org: org
    } do
      project = project_fixture(%{user: user, org: org})
      conversation = project_conversation_fixture(%{project: project})
      run = project_run_fixture(%{conversation: conversation, user: user})

      {:ok, first} =
        ProjectConversations.append_event(run, %{
          sequence: 99,
          event_type: "user_message",
          content: "first"
        })

      {:ok, second} =
        ProjectConversations.append_event(run, %{
          sequence: 99,
          event_type: "assistant_message",
          content: "second"
        })

      assert first.sequence == 0
      assert second.sequence == 1
      assert Map.fetch!(Repo.reload!(run), :event_count) == 2
    end
  end

  describe "cancel_run/1" do
    test "marks a running run as canceled and records an event", %{user: user, org: org} do
      project = project_fixture(%{user: user, org: org})
      conversation = project_conversation_fixture(%{project: project})
      run = project_run_fixture(%{conversation: conversation, user: user})
      {:ok, running} = ProjectConversations.mark_run_running(run)

      assert {:ok, canceled} = ProjectConversations.cancel_run(running)
      assert canceled.status == "canceled"
      assert canceled.error_message == "Canceled by user"
      assert %DateTime{} = canceled.completed_at
      assert is_integer(canceled.duration_ms)

      assert [
               %{
                 event_type: "canceled",
                 content: "Canceled by user",
                 metadata: %{"status" => "canceled", "reason" => "user_cancelled"}
               }
             ] = ProjectConversations.list_events(run.id)
    end

    test "is idempotent under concurrent callers", %{user: user, org: org} do
      project = project_fixture(%{user: user, org: org})
      conversation = project_conversation_fixture(%{project: project})
      run = project_run_fixture(%{conversation: conversation, user: user})
      {:ok, run} = ProjectConversations.mark_run_running(run)
      parent = self()

      results =
        1..8
        |> Task.async_stream(
          fn _ ->
            Sandbox.allow(Blackboex.Repo, parent, self())
            ProjectConversations.cancel_run(run)
          end,
          max_concurrency: 8,
          timeout: 5_000
        )
        |> Enum.map(fn {:ok, result} -> result end)

      assert Enum.all?(results, &match?({:ok, %{status: "canceled"}}, &1))

      assert [%{event_type: "canceled", content: "Canceled by user"}] =
               ProjectConversations.list_events(run.id)

      assert Repo.reload!(run).status == "canceled"
    end
  end
end
