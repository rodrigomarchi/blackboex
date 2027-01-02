defmodule BlackboexWeb.PublicChatLiveTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutor
  alias Blackboex.Interfaces

  defp open(conn, chat) do
    {:ok, view, _html} = live(conn, ~p"/c/#{chat.token}")
    view
  end

  defp write(view, text),
    do: view |> form("#public-chat-composer", %{message: text}) |> render_submit()

  # The flow ends, and the page looks again
  defp answer(view) do
    %{conversation_id: id, turns: turns} = :sys.get_state(view.pid).socket.assigns
    FlowExecutor.execute(List.last(turns).id)
    send(view.pid, {:check, id})
    render(view)
  end

  test "a person talks without an account, and starts again", %{conn: conn} do
    chat = chat_fixture(%{title: "Help desk", greeting: "Hello there", suggestions: ["Prices?"]})
    view = open(conn, chat)
    html = render(view)
    assert html =~ "Help desk"
    assert html =~ "Hello there"

    view |> element("[data-role=suggestions] button") |> render_click()
    assert_has(view, "[data-role=reply][data-state=running]")
    refute_has(view, "[data-role=suggestions]")
    assert_push_event(view, "chat:conversation", %{id: id})

    # One at a time
    write(view, "Hurry")
    assert length(Interfaces.turns(chat, id)) == 1
    assert answer(view) =~ "You said: Prices?"

    write(view, "**Thanks**")
    assert answer(view) =~ "<strong>Thanks</strong>"
    assert_push_event(view, "chat:conversation", %{id: ^id})

    view |> element("[data-testid=chat-new]") |> render_click()
    assert_push_event(view, "chat:conversation", %{id: nil})
    refute_has(view, "[data-role=turn]")
    write(view, "Another")
    assert Interfaces.count_conversations(chat) == 2
  end

  test "goes on after a reload, but not with the conversation of another chat", %{conn: conn} do
    chat = chat_fixture()
    {:ok, id} = Interfaces.send_message(chat, nil, %{text: "Before", uploads: []}, nil)
    view = open(conn, chat)
    assert render_hook(view, "resume", %{id: id}) =~ "Before"
    assert answer(view) =~ "You said: Before"

    for wrong <- [id, "x"] do
      other = open(conn, chat_fixture())
      refute render_hook(other, "resume", %{id: wrong}) =~ "Before"
      assert_push_event(other, "chat:conversation", %{id: nil})
    end
  end

  test "does not show why it failed, and sends it again", %{conn: conn} do
    chat = chat_fixture()
    view = open(conn, chat)
    write(view, "Hello")
    [%{id: id}] = Interfaces.list_answers(chat)
    {:ok, _} = id |> FlowExecutions.get_execution() |> FlowExecutions.fail_execution("secret")
    send(view.pid, {:check, :sys.get_state(view.pid).socket.assigns.conversation_id})
    html = render(view)
    assert html =~ "Something went wrong"
    refute html =~ "secret"

    view |> element("button", "Try again") |> render_click()
    assert answer(view) =~ "You said: Hello"
    refute_has(view, "button", "Try again")
  end

  test "waits for a person of the team", %{conn: conn} do
    chat = chat_fixture(%{nodes: [{"approval", %{"title" => "Check"}}]})
    view = open(conn, chat)
    write(view, "Hello")
    assert answer(view) =~ "A person has to look at this"
    # The person can write more meanwhile
    write(view, "Are you there?")
    assert length(Interfaces.list_answers(chat)) == 2
  end

  test "says when there are too many messages, or a long one", %{conn: conn} do
    chat = chat_fixture(%{hourly_limit: 1})
    view = open(conn, chat)
    assert write(view, String.duplicate("a", 4_001)) =~ "Use at most 4000 characters"
    write(view, "One")
    answer(view)
    assert write(view, "Two") =~ "Too many people"
    render_hook(view, "send", %{message: %{a: 1}})
    assert length(Interfaces.list_answers(chat)) == 1
  end

  test "keeps the conversation when the chat closes", %{conn: conn} do
    chat = chat_fixture()
    view = open(conn, chat)
    write(view, "Hello")
    answer(view)
    {:ok, _chat} = Interfaces.unpublish(chat)
    # Who was writing can copy the text
    html = write(view, "More")
    assert html =~ "This chat just closed"
    assert html =~ "You said: Hello"
    assert_has(view, "#public-chat-composer")
    render_hook(view, "retry", %{})
    assert length(Interfaces.list_answers(chat)) == 1

    view = open(conn, chat)
    assert render(view) =~ "This chat is closed"
    refute_has(view, "#public-chat-composer")
    {:ok, _view, html} = live(conn, ~p"/c/nothing")
    assert html =~ "There is nothing here"
    # The address of a form is not one of a chat
    {:ok, _view, html} = live(conn, ~p"/c/#{form_fixture().token}")
    assert html =~ "There is nothing here"
  end

  describe "a chat for the project" do
    setup do
      {user, org} = user_and_org_fixture()
      project = project_fixture(%{user: user, org: org})
      place = %{user: user, org: org, project: project}
      %{owner: user, chat: chat_fixture(Map.merge(place, %{access: "project", title: "Private"}))}
    end

    test "asks to log in, and comes back", %{conn: conn, chat: chat, owner: owner} do
      {:ok, view, html} = live(conn, ~p"/c/#{chat.token}")
      assert html =~ "Log in to open it"
      refute html =~ "Private"
      render_hook(view, "send", %{message: "Hi"})
      render_hook(view, "resume", %{id: Ecto.UUID.generate()})
      assert Interfaces.list_answers(chat) == []

      conn = get(conn, ~p"/c/#{chat.token}/log-in")
      assert get_session(conn, :user_return_to) == ~p"/c/#{chat.token}"
      view = conn |> recycle() |> log_in_user(owner) |> open(chat)
      write(view, "Hi")
      email = owner.email
      assert [%{input: %{"submitted_by" => ^email}}] = Interfaces.list_answers(chat)
    end

    test "is closed for who is not in the project", %{conn: conn, chat: chat} do
      html = conn |> log_in_user(user_fixture()) |> open(chat) |> render()
      assert html =~ "Your account cannot see its project"
      refute html =~ "Private"
    end
  end

  describe "files" do
    test "only when the chat takes them", %{conn: conn} do
      view = open(conn, chat_fixture())
      refute_has(view, "input[type=file]")
    end

    test "go with the message, and the person sees them", %{conn: conn} do
      code = ~S|if state["fail"], do: raise("no"), else: {input["files"], state}|
      chat = chat_fixture(%{accept_files: true, nodes: [{"elixir_code", %{"code" => code}}]})
      view = open(conn, chat)

      for name <- ["a.png", "b.png"] do
        view
        |> file_input("#public-chat-composer", :files, [%{name: name, content: png()}])
        |> render_upload(name)
      end

      view |> element("[aria-label='Remove b.png']") |> render_click()
      write(view, "")
      assert_has(view, "[data-role=turn] [data-role=file]", "a.png")
      # The name of the file is not also a message
      refute_has(view, "[data-role=message]")
      refute_has(view, "[data-role=chosen-file]")

      # The answer is a file too
      answer(view)
      assert_has(view, "[data-role=reply] [data-role=file]", "a.png")
    end

    test "go again when the person tries again", %{conn: conn} do
      chat =
        chat_fixture(%{
          accept_files: true,
          nodes: [{"elixir_code", %{"code" => ~S|raise("no")|}}]
        })

      view = open(conn, chat)

      view
      |> file_input("#public-chat-composer", :files, [%{name: "a.png", content: png()}])
      |> render_upload("a.png")

      write(view, "Read it")
      answer(view)
      view |> element("button", "Try again") |> render_click()
      %{conversation_id: id} = :sys.get_state(view.pid).socket.assigns

      assert [%{files: [%{"name" => "a.png"}]}, %{message: "Read it", files: [again]}] =
               Interfaces.turns(chat, id)

      assert again["name"] == "a.png"
    end
  end
end
