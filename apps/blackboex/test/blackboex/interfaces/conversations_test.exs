defmodule Blackboex.Interfaces.ConversationsTest do
  use Blackboex.DataCase, async: false

  import Mox

  @moduletag :integration

  alias Blackboex.Files
  alias Blackboex.Files.Upload
  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutor
  alias Blackboex.Flows
  alias Blackboex.Interfaces
  alias Blackboex.LLM.ClientMock
  alias Blackboex.Samples.FlowTemplates.Builder
  alias Blackboex.Tables

  defp opened(chat), do: Interfaces.get_by_token(chat.token, "chat")

  defp send_text(chat, conversation_id, text, user),
    do: Interfaces.send_message(chat, conversation_id, %{text: text, uploads: []}, user)

  # Sends a message, and the flow answers it
  defp talk(chat, conversation_id, text, user \\ nil) do
    {:ok, id} = send_text(chat, conversation_id, text, user)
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
               "files" => [],
               "history" => [
                 %{"role" => "person", "text" => "Hello", "files" => []},
                 %{"role" => "assistant", "text" => "You said: Hello", "files" => []}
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

      {:ok, ^id} = send_text(chat, id, "again", nil)
      %{id: execution_id} = List.last(Interfaces.turns(chat, id))

      assert Enum.map(FlowExecutions.get_execution(execution_id).input["history"], & &1["text"]) ==
               ["data", ~s({"a":1,"b":2}), "fail"]
    end

    test "an answer says which documents it used, and the history does not have the marks" do
      chat = opened(chat_fixture())
      project = Blackboex.Repo.preload(chat.flow, :project).project
      collection = collection_fixture(%{project: project})
      document_fixture(collection, %{name: "Refunds", text: "A refund takes ten days."})
      tool = %{"type" => "knowledge", "id" => collection.id}

      node =
        {"ai", %{"instructions" => "Answer", "tools" => [tool]}}

      set_definition!(
        chat.flow,
        linear_definition([node],
          start: %{"payload_schema" => [Builder.field("message", "string", true)]}
        )
      )

      expect(ClientMock, :stream_text, fn _messages, options ->
        assert options[:system] =~ "[doc:"
        [%{name: name}] = options[:tools]
        {:ok, tool_calls_fixture([{name, %{"query" => "refund"}}])}
      end)

      expect(ClientMock, :stream_text, fn messages, _options ->
        [mark] = Regex.run(~r/\[doc:\w{8}\]/, hd(List.last(messages).content).text)
        {:ok, %{content: "Ten days #{mark}. Never less [doc:00000000].", usage: %{}}}
      end)

      id = talk(chat, nil, "How long?")

      assert [%{result: {:done, "Ten days\u00B9. Never less."}, sources: sources}] =
               Interfaces.turns_of(chat, id, nil)

      assert sources == [%{number: 1, document: "Refunds", place: nil}]

      {:ok, ^id} = send_text(chat, id, "Thanks", nil)
      assert [_, %{id: execution_id, sources: []}] = Interfaces.turns(chat, id)
      assert [_, answer] = FlowExecutions.get_execution(execution_id).input["history"]
      assert answer["text"] == "Ten days. Never less."
    end

    test "the model hears about sources only when a result can come from documents" do
      chat = opened(chat_fixture())
      project = Blackboex.Repo.preload(chat.flow, :project).project
      table = table_fixture(%{project: project})

      set_ai!(chat, %{
        "tools" => [%{"type" => "table", "id" => table.id, "actions" => ["find"]}]
      })

      me = self()

      expect(ClientMock, :stream_text, 2, fn _messages, options ->
        send(me, {:system, options[:system]})
        {:ok, %{content: "Yes", usage: %{}}}
      end)

      talk(chat, nil, "Can I?")
      assert_received {:system, system}
      refute system =~ "[doc:"

      # A step before this one searched the documents
      hit = ~S|{%{"message" => "Can I?", "source" => "[doc:1a2b3c4d]"}, state}|
      definition = [{"elixir_code", %{"code" => hit}}, {"ai", %{"instructions" => "Answer"}}]
      set_definition!(chat.flow, linear_definition(definition))

      talk(opened(chat), nil, "Can I?")
      assert_received {:system, system}
      assert system =~ "[doc:"
    end

    test "a person reads the answer while the AI writes it, and not its work before" do
      chat = opened(chat_fixture())
      project = Blackboex.Repo.preload(chat.flow, :project).project
      collection = collection_fixture(%{project: project})
      tool = %{"type" => "knowledge", "id" => collection.id}
      set_ai!(chat, %{"tools" => [tool]})

      expect(ClientMock, :stream_text, fn _messages, options ->
        [%{name: name}] = options[:tools]
        {:ok, tool_calls_fixture([{name, %{"query" => "refund"}}], "I will look for it")}
      end)

      expect(ClientMock, :stream_text, fn _messages, _options ->
        {:ok, stream_response_fixture(["Ten ", "days"], %{input_tokens: 5, output_tokens: 2})}
      end)

      {:ok, id} = send_text(chat, nil, "How long?", nil)
      [%{id: turn_id}] = Interfaces.turns(chat, id)
      Interfaces.follow_answer(turn_id)
      FlowExecutor.execute(turn_id)

      assert written(turn_id) == ["", "I will look for it", "", "", "Ten ", "Ten days"]
      assert_received {:answered, ^turn_id}
      assert [%{result: {:done, "Ten days"}}] = Interfaces.turns(chat, id)
    end

    test "nothing is written before its time when another step changes the text", _ctx do
      code = {"elixir_code", %{"code" => "{String.upcase(input), state}"}}
      chat = opened(chat_fixture())
      set_ai!(chat, %{}, [code])
      expect(ClientMock, :stream_text, fn _, _ -> {:ok, %{content: "hi", usage: %{}}} end)

      {:ok, id} = send_text(chat, nil, "Hello", nil)
      [%{id: turn_id}] = Interfaces.turns(chat, id)
      Interfaces.follow_answer(turn_id)
      FlowExecutor.execute(turn_id)

      assert written(turn_id) == []
      assert_received {:answered, ^turn_id}
      assert [%{result: {:done, "HI"}}] = Interfaces.turns(chat, id)
    end

    test "a source that is not complete is not in the text yet" do
      for {text, shown} <- [
            {"Ten days [doc:1a2b", "Ten days"},
            {"Ten days [doc:1a2b3c4d]. Never", "Ten days. Never"},
            {"A [link](https://x.example) and", "A [link](https://x.example) and"}
          ],
          do: assert(Interfaces.unfinished_answer(text) == shown)
    end

    defp set_ai!(chat, data, others \\ []) do
      set_definition!(
        chat.flow,
        linear_definition([{"ai", Map.merge(%{"instructions" => "Answer"}, data)} | others],
          start: %{"payload_schema" => [Builder.field("message", "string", true)]}
        )
      )
    end

    defp written(turn_id) do
      receive do
        {:writing, ^turn_id, text} -> [text | written(turn_id)]
      after
        0 -> []
      end
    end

    test "waits for the answer before another message" do
      chat = opened(chat_fixture())
      {:ok, id} = send_text(chat, nil, "One", nil)
      assert [%{result: :running}] = Interfaces.turns(chat, id)
      assert {:error, :busy} = send_text(chat, id, "Two", nil)
      assert {:ok, other} = send_text(chat, nil, "Two", nil)
      assert other != id
    end

    test "refuses what is empty or too long, and removes what the database refuses" do
      chat = opened(chat_fixture())
      long = String.duplicate("a", Interfaces.max_message_length() + 1)
      assert {:error, :empty} = send_text(chat, nil, " \n\0", nil)
      assert {:error, :too_long} = send_text(chat, nil, long, nil)
      assert {:ok, id} = send_text(chat, nil, "a\0b", nil)
      assert [%{message: "ab"}] = Interfaces.turns(chat, id)
    end

    test "has the limit of the page, and closes with it" do
      chat = opened(chat_fixture(%{hourly_limit: 1}))
      {:ok, _id} = send_text(chat, nil, "One", nil)
      assert {:error, :limit} = send_text(chat, nil, "Two", nil)
      {:ok, _chat} = Interfaces.unpublish(chat)
      assert {:error, :closed} = send_text(chat, nil, "Two", nil)
      {:ok, _chat} = Interfaces.delete(chat)
      assert {:error, :closed} = send_text(chat, nil, "Two", nil)
    end

    test "a conversation of another chat starts as a new one" do
      other = opened(chat_fixture())
      id = talk(other, nil, "Hello")
      chat = opened(chat_fixture())

      for wrong <- [id, "x", Ecto.UUID.generate()] do
        assert {:ok, new} = send_text(chat, wrong, "Hi", nil)
        assert new != wrong
        assert [%{message: "Hi"}] = Interfaces.turns(chat, new)
      end
    end
  end

  describe "send_message/4 with files" do
    defp photo(name \\ "photo.png"), do: %Upload{name: name, content: png()}

    test "a message can have only files, and the next ones have them in the history" do
      chat = opened(chat_fixture(%{accept_files: true}))
      message = %{text: "", uploads: [photo()]}
      assert {:ok, id} = Interfaces.send_message(chat, nil, message, nil)

      assert [%{id: execution_id, message: "photo.png", files: [%{"name" => "photo.png"} = file]}] =
               Interfaces.turns(chat, id)

      assert %{source: "chat", content_type: "image/png"} =
               stored = Files.get(chat.flow.project_id, file["file_id"])

      assert %{executions: [%{id: ^execution_id}]} = Files.uses(stored)
      FlowExecutor.execute(execution_id)

      talk(chat, id, "What is it?")
      execution = FlowExecutions.get_execution(List.last(Interfaces.turns(chat, id)).id)
      assert [%{"role" => "person", "files" => [^file]}, _answer] = execution.input["history"]
      assert execution.input["files"] == []
    end

    test "only where the chat takes them, and not too many or too large" do
      send = &Interfaces.send_message(&1, nil, %{text: "Hi", uploads: &2}, nil)
      closed = opened(chat_fixture())
      assert {:error, :closed} = send.(closed, [photo()])

      chat = opened(chat_fixture(%{accept_files: true}))
      many = List.duplicate(photo(), Interfaces.max_message_files() + 1)
      assert {:error, :too_many_files} = send.(chat, many)
      empty = %Upload{name: "a.txt", content: ""}
      assert {:error, {:file, "a.txt is empty"}} = send.(chat, [photo(), empty])
      assert Files.list(chat.flow.project_id) == []
      assert {:error, {:file, "must be a file"}} = send.(chat, [%{"file_id" => "x"}])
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
    assert {:ok, other} = send_text(chat, id, "Hi", member)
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
      assert Interfaces.chat_problem(flow) =~ "must be a whole number"
    end

    test "a flow that changed after closes the chat" do
      chat = opened(chat_fixture())
      fields = [Builder.field("email", "string", true)]
      definition = linear_definition([], start: %{"payload_schema" => fields})
      {:ok, _flow} = Flows.update_definition(chat.flow, definition)
      assert {:error, :closed} = send_text(chat, nil, "Hi", nil)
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

        expect(ClientMock, :stream_text, fn _messages, options ->
          assert options[:system] =~ "a person in a chat"
          assert length(options[:tools]) == if(starter.id == "team", do: 0, else: 1)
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

      expect(ClientMock, :stream_text, fn _messages, _options ->
        {:ok, tool_calls_fixture([{name, %{"action" => "delete", "filters" => []}}])}
      end)

      expect(ClientMock, :stream_text, fn messages, _options ->
        assert hd(List.last(messages).content).text =~ "action must be one of: find"
        {:ok, %{content: "I cannot do that", usage: %{}}}
      end)

      talk(opened(chat), nil, "Delete everything")
      assert Tables.count_rows(table) == {:ok, 3}
    end
  end
end
