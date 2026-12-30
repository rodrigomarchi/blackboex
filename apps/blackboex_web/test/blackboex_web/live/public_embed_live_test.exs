defmodule BlackboexWeb.PublicEmbedLiveTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  alias Blackboex.FlowExecutor
  alias Blackboex.Interfaces

  test "a chat works without a session, and has no frame of its own", %{conn: conn} do
    chat = chat_fixture(%{title: "Help desk"})
    {:ok, view, html} = live(conn, "/embed/c/#{chat.token}")
    assert html =~ "Help desk"
    refute html =~ "Made with"

    view |> form("#public-chat-composer", %{message: "Hello"}) |> render_submit()
    [%{id: id}] = Interfaces.list_answers(chat)
    FlowExecutor.execute(id)
    send(view.pid, {:check, :sys.get_state(view.pid).socket.assigns.conversation_id})
    assert render(view) =~ "You said: Hello"
  end

  test "shows the answer while the AI writes it", %{conn: conn} do
    chat = chat_fixture()
    {:ok, view, _html} = live(conn, "/c/#{chat.token}")
    view |> form("#public-chat-composer", %{message: "Hello"}) |> render_submit()
    [%{id: id}] = Interfaces.list_answers(chat)

    send(view.pid, {:writing, id, ""})
    refute_has(view, "[data-role=writing]")
    send(view.pid, {:writing, id, "We are **open** on"})
    assert view |> element("[data-role=writing]") |> render() =~ "<strong>open</strong>"

    # Of another one
    send(view.pid, {:writing, Ecto.UUID.generate(), "Something else"})
    refute render(view) =~ "Something else"

    # The end of the flow says it, before the page looks again
    FlowExecutor.execute(id)
    assert render(view) =~ "You said: Hello"
    refute_has(view, "[data-role=writing]")
  end

  test "a form says how tall it is", %{conn: conn} do
    form = form_fixture(%{title: "Contact us"})
    {:ok, view, html} = live(conn, "/embed/f/#{form.token}")
    assert html =~ "Contact us"
    refute html =~ "Made with"
    assert_has(view, "[phx-hook=FrameHeight]")

    {:ok, view, _html} = live(conn, ~p"/f/#{form.token}")
    refute_has(view, "[phx-hook=FrameHeight]")
  end

  test "one for the project is not there, also for somebody of the project", %{conn: conn} do
    %{user: user, org: org} = create_user_and_org(%{})
    place = %{user: user, org: org, access: "project", title: "Internal"}
    chat = chat_fixture(place)
    form = form_fixture(place)

    for path <- ["/embed/c/#{chat.token}", "/embed/f/#{form.token}"] do
      {:ok, _view, html} = live(log_in_user(conn, user), path)
      refute html =~ "Internal"
      refute html =~ "Log in"
    end
  end
end
