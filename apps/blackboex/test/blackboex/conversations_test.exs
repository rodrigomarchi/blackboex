defmodule Blackboex.ConversationsTest do
  use Blackboex.DataCase, async: false

  @moduletag :unit

  alias Blackboex.Conversations
  alias Blackboex.Conversations.Conversation

  setup [:create_user_and_org, :create_api]

  describe "get_or_create_conversation/3" do
    test "concurrent callers return the same conversation", %{api: api, org: org} do
      results =
        1..8
        |> Task.async_stream(
          fn _ ->
            Conversations.get_or_create_conversation(api.id, org.id, api.project_id)
          end,
          max_concurrency: 8,
          timeout: 5_000
        )
        |> Enum.map(fn {:ok, result} -> result end)

      ids = for {:ok, %Conversation{id: id}} <- results, do: id

      assert length(ids) == 8
      assert length(Enum.uniq(ids)) == 1
    end
  end

  describe "append_event/1" do
    setup %{api: api, org: org, user: user} do
      conversation = conversation_fixture(api.id, org.id, api.project_id)

      run =
        run_fixture(%{
          conversation_id: conversation.id,
          api_id: api.id,
          user_id: user.id,
          organization_id: org.id,
          project_id: api.project_id
        })

      %{conversation: conversation, run: run}
    end

    test "concurrent appends auto-assign contiguous unique sequence numbers", %{
      conversation: conversation,
      run: run
    } do
      results =
        1..12
        |> Task.async_stream(
          fn index ->
            Conversations.append_event(%{
              run_id: run.id,
              conversation_id: conversation.id,
              event_type: "system_message",
              content: "event #{index}"
            })
          end,
          max_concurrency: 12,
          timeout: 5_000
        )
        |> Enum.map(fn {:ok, result} -> result end)

      assert Enum.all?(results, &match?({:ok, _event}, &1))

      sequences =
        run.id
        |> Conversations.list_events()
        |> Enum.map(& &1.sequence)

      assert sequences == Enum.to_list(0..11)
      assert Repo.reload!(run).event_count == 12
    end

    test "caller-supplied sequence is ignored under the run lock", %{
      conversation: conversation,
      run: run
    } do
      assert {:ok, first} =
               Conversations.append_event(%{
                 run_id: run.id,
                 conversation_id: conversation.id,
                 sequence: 99,
                 event_type: "system_message",
                 content: "first"
               })

      assert {:ok, second} =
               Conversations.append_event(%{
                 run_id: run.id,
                 conversation_id: conversation.id,
                 sequence: 99,
                 event_type: "assistant_message",
                 content: "second"
               })

      assert first.sequence == 0
      assert second.sequence == 1
      assert Repo.reload!(run).event_count == 2
    end
  end

  describe "cancel_run/1" do
    setup %{api: api, org: org, user: user} do
      conversation = conversation_fixture(api.id, org.id, api.project_id)

      run =
        run_fixture(%{
          conversation_id: conversation.id,
          api_id: api.id,
          user_id: user.id,
          organization_id: org.id,
          project_id: api.project_id
        })

      {:ok, run} = Conversations.update_run_metrics(run, %{started_at: DateTime.utc_now()})
      {:ok, running} = Conversations.complete_run(run, %{status: "running"})

      %{conversation: conversation, run: running}
    end

    test "concurrent callers append one cancellation event", %{run: run} do
      results =
        1..8
        |> Task.async_stream(
          fn _ ->
            Conversations.cancel_run(run)
          end,
          max_concurrency: 8,
          timeout: 5_000
        )
        |> Enum.map(fn {:ok, result} -> result end)

      assert Enum.all?(results, &match?({:ok, %{status: "cancelled"}}, &1))

      assert [%{event_type: "status_change", content: "cancelled"}] =
               Conversations.list_events(run.id)

      assert Repo.reload!(run).status == "cancelled"
    end
  end
end
