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
  end
end
