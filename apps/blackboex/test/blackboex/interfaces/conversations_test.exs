defmodule Blackboex.Interfaces.ConversationsTest do
  use Blackboex.DataCase, async: false

  import Mox

  @moduletag :integration

  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutor
  alias Blackboex.Flows
  alias Blackboex.Interfaces
  alias Blackboex.LLM.ClientMock
  alias Blackboex.Samples.FlowTemplates.Builder
  alias Blackboex.Tables

  defp opened(chat), do: Interfaces.get_by_token(chat.token, "chat")

  # Sends a message, and the flow answers it
  defp talk(chat, conversation_id, text, user \\ nil) do
    {:ok, id} = Interfaces.send_message(chat, conversation_id, text, user)
    FlowExecutor.execute(List.last(Interfaces.turns(chat, id)).id)
    id
  end

  describe "send_message/4" do
    test "each message starts the flow with the history" do
      chat = opened(chat_fixture())
      id = talk(chat, nil, " Hello ")

      assert [%{message: "Hello", result: {:done, "You said: Hello"}}] =
               Interfaces.turns(chat, id)

      assert talk(chat, id, "And now?") == id
      assert [_, %{id: execution_id}] = Interfaces.turns(chat, id)

      assert FlowExecutions.get_execution(execution_id).input == %{
               "message" => "And now?",
               "conversation_id" => id,
               "history" => [
                 %{"role" => "person", "text" => "Hello"},
                 %{"role" => "assistant", "text" => "You said: Hello"}
               ]
             }
    end

    test "the history has data as JSON, and no answer when the flow failed" do
      code = ~S"""
      if input["message"] == "fail", do: raise("no"), else: {%{"a" => 1, "b" => 2}, state}
      """

      chat = opened(chat_fixture(%{nodes: [{"elixir_code", %{"code" => code}}]}))
      id = chat |> talk(nil, "data") |> then(&talk(chat, &1, "fail"))
      assert [%{result: {:done, %{"a" => 1}}}, %{result: :failed}] = Interfaces.turns(chat, id)

      {:ok, ^id} = Interfaces.send_message(chat, id, "again", nil)
      %{id: execution_id} = List.last(Interfaces.turns(chat, id))

      assert Enum.map(FlowExecutions.get_execution(execution_id).input["history"], & &1["text"]) ==
               ["data", ~s({"a":1,"b":2}), "fail"]
    end

    test "waits for the answer before another message" do
      chat = opened(chat_fixture())
      {:ok, id} = Interfaces.send_message(chat, nil, "One", nil)
      assert [%{result: :running}] = Interfaces.turns(chat, id)
      assert {:error, :busy} = Interfaces.send_message(chat, id, "Two", nil)
      assert {:ok, other} = Interfaces.send_message(chat, nil, "Two", nil)
      assert other != id
    end

    test "refuses what is empty or too long, and removes what the database refuses" do
      chat = opened(chat_fixture())
      long = String.duplicate("a", Interfaces.max_message_length() + 1)
      assert {:error, :empty} = Interfaces.send_message(chat, nil, " \n\0", nil)
      assert {:error, :too_long} = Interfaces.send_message(chat, nil, long, nil)
      assert {:ok, id} = Interfaces.send_message(chat, nil, "a\0b", nil)
      assert [%{message: "ab"}] = Interfaces.turns(chat, id)
    end

    test "has the limit of the page, and closes with it" do
      chat = opened(chat_fixture(%{hourly_limit: 1}))
      {:ok, _id} = Interfaces.send_message(chat, nil, "One", nil)
      assert {:error, :limit} = Interfaces.send_message(chat, nil, "Two", nil)
      {:ok, _chat} = Interfaces.unpublish(chat)
      assert {:error, :closed} = Interfaces.send_message(chat, nil, "Two", nil)
      {:ok, _chat} = Interfaces.delete(chat)
      assert {:error, :closed} = Interfaces.send_message(chat, nil, "Two", nil)
    end

    test "a conversation of another chat starts as a new one" do
      other = opened(chat_fixture())
      id = talk(other, nil, "Hello")
      chat = opened(chat_fixture())

      for wrong <- [id, "x", Ecto.UUID.generate()] do
        assert {:ok, new} = Interfaces.send_message(chat, wrong, "Hi", nil)
        assert new != wrong
        assert [%{message: "Hi"}] = Interfaces.turns(chat, new)
      end
    end
  end

  test "in a chat of the project, nobody continues the conversation of another person" do
    {user, org} = user_and_org_fixture()
    project = project_fixture(%{user: user, org: org})
    chat = opened(chat_fixture(%{user: user, org: org, project: project, access: "project"}))
    member = user_fixture()
    org_member_fixture(%{org: org, user: member, role: :admin})

    id = talk(chat, nil, "Mine", user)
    assert [%{from: from}] = Interfaces.turns_of(chat, id, user)
    assert from == user.email
    assert Interfaces.turns_of(chat, id, member) == []
    assert Interfaces.turns_of(chat, id, nil) == []
    assert {:ok, other} = Interfaces.send_message(chat, id, "Hi", member)
    assert other != id
  end

  describe "publish/1" do
    test "needs a Start step that takes only a message" do
      fields = [Builder.field("message", "string", true), Builder.field("email", "string", true)]
      chat = chat_fixture(%{payload_schema: fields, published: false})
      assert {:error, reason} = Interfaces.publish(chat)
      assert reason =~ "`email` is required"
      refute Repo.reload!(chat).published
      refute Repo.reload!(chat.flow).status == "active"

      assert Interfaces.chat_problem(chat_fixture(%{payload_schema: []}).flow) == nil
      number = [Builder.field("message", "integer", true)]
      flow = chat_fixture(%{payload_schema: number, published: false}).flow
      assert Interfaces.chat_problem(flow) =~ "must be an integer"
    end

    test "a flow that changed after closes the chat" do
      chat = opened(chat_fixture())
      fields = [Builder.field("email", "string", true)]
      definition = linear_definition([], start: %{"payload_schema" => fields})
      {:ok, _flow} = Flows.update_definition(chat.flow, definition)
      assert {:error, :closed} = Interfaces.send_message(chat, nil, "Hi", nil)
    end
  end

  test "suggestions are few, short and never empty" do
    chat = chat_fixture()
    assert {:ok, %{suggestions: ["One"]}} = Interfaces.update(chat, %{suggestions: [" One ", ""]})
    assert {:error, changeset} = Interfaces.update(chat, %{suggestions: List.duplicate("a", 5)})
    assert %{suggestions: [_]} = errors_on(changeset)
    long = [String.duplicate("a", 101)]
    assert {:error, _changeset} = Interfaces.update(chat, %{suggestions: long})
  end

  test "list_conversations/2 has how each one started and how it is" do
    chat = opened(chat_fixture())
    first = talk(chat, nil, "First")
    second = talk(chat, nil, "Second")
    talk(chat, first, "More")

    assert [
             %{id: ^first, message: "First", turns: 2, status: "completed", from: nil},
             %{id: ^second, message: "Second", turns: 1, last_at: %DateTime{}}
           ] = Interfaces.list_conversations(chat)

    assert [%{id: ^second}] = Interfaces.list_conversations(chat, limit: 1, offset: 1)
    assert Interfaces.count_conversations(chat) == 2
    assert Interfaces.count_conversations(chat_fixture()) == 0
    assert Interfaces.use_counts([chat], 1)[chat.id].total == 3
  end

  describe "starters" do
    setup do
      {user, org} = user_and_org_fixture()
      %{user: user, project: project_fixture(%{user: user, org: org})}
    end

    test "every one publishes and answers with AI, which knows that a person reads", ctx do
      for starter <- Interfaces.starters("chat") do
        assert {:ok, chat} =
                 Interfaces.create_from_starter(ctx.project, ctx.user, "chat", starter.id)

        assert {:ok, chat} = Interfaces.publish(chat)

        expect(ClientMock, :generate_text, fn _messages, options ->
          assert options[:system] =~ "a person in a chat"
          assert length(options[:tools]) == if(starter.table, do: 1, else: 0)
          {:ok, %{content: "Hi there", usage: %{}}}
        end)

        chat = opened(chat)
        id = talk(chat, nil, "Hello", ctx.user)
        assert [%{result: {:done, "Hi there"}}] = Interfaces.turns(chat, id)
      end
    end

    test "what a person writes cannot change the table of questions", ctx do
      {:ok, chat} = Interfaces.create_from_starter(ctx.project, ctx.user, "chat", "support")
      {:ok, chat} = Interfaces.publish(chat)
      table = Tables.get_by_slug(ctx.project.id, "questions-and-answers")
      name = "table_questions_and_answers"

      expect(ClientMock, :generate_text, fn _messages, _options ->
        {:ok, tool_calls_fixture([{name, %{"action" => "delete", "filters" => []}}])}
      end)

      expect(ClientMock, :generate_text, fn messages, _options ->
        assert hd(List.last(messages).content).text =~ "action must be one of: find"
        {:ok, %{content: "I cannot do that", usage: %{}}}
      end)

      talk(opened(chat), nil, "Delete everything")
      assert Tables.count_rows(table) == {:ok, 3}
    end
  end
end
