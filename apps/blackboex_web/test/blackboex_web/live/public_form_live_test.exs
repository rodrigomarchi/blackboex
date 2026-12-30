defmodule BlackboexWeb.PublicFormLiveTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutor
  alias Blackboex.Interfaces

  defp send_answers(view, answers),
    do: view |> form("#public-form", %{answers: answers}) |> render_submit()

  defp check(view) do
    %{execution_id: id} = :sys.get_state(view.pid).socket.assigns
    FlowExecutor.execute(id)
    send(view.pid, {:check, id})
    render(view)
  end

  test "anyone answers without an account", %{conn: conn} do
    form = form_fixture(%{title: "Join us", done_message: "See you soon!"})
    {:ok, view, html} = live(conn, ~p"/f/#{form.token}")
    assert html =~ "Join us"

    html = send_answers(view, %{"name" => "", "email" => "ana", "age" => "7"})
    assert html =~ "Is required"
    assert html =~ "Is not a valid email"
    assert html =~ "Must be at least 18"
    assert html =~ ~s(value="ana")
    assert Interfaces.list_answers(form) == []

    assert send_answers(view, %{"name" => "Ana", "email" => "", "age" => ""}) =~ "See you soon!"
    assert [%{input: %{"name" => "Ana"}}] = Interfaces.list_answers(form)
    refute render(view) =~ "false"

    html = view |> element("button", "Send another") |> render_click()
    refute html =~ "See you soon!"
    refute html =~ ~s(value="Ana")
  end

  test "shows few options as buttons, and reads every type", %{conn: conn} do
    schema = [
      %{"name" => "agree", "type" => "boolean", "required" => true},
      %{"name" => "size", "type" => "string", "constraints" => %{"enum" => ["S", "M"]}},
      %{"name" => "extra", "type" => "object"},
      %{"name" => "tags", "type" => "array", "constraints" => %{"item_type" => "string"}}
    ]

    form = form_fixture(%{payload_schema: schema})
    {:ok, view, html} = live(conn, ~p"/f/#{form.token}")
    assert html =~ "One in each line"
    assert_has(view, "input[type=radio][value=M]")

    assert send_answers(view, %{"agree" => "true", "extra" => "{"}) =~ "Is not valid JSON"

    send_answers(view, %{
      "agree" => "true",
      "size" => "M",
      "extra" => ~s({"a": 1}),
      "tags" => "x\ny"
    })

    assert [%{input: input}] = Interfaces.list_answers(form)

    assert input == %{
             "agree" => true,
             "size" => "M",
             "extra" => %{"a" => 1},
             "tags" => ["x", "y"]
           }
  end

  describe "the answer of the flow" do
    test "appears when it ends", %{conn: conn} do
      form = form_fixture(%{ending: "result"})
      {:ok, view, _html} = live(conn, ~p"/f/#{form.token}")
      assert send_answers(view, %{"name" => "Ana", "age" => "31"}) =~ "Working on it"
      assert check(view) =~ "31"
      assert_has(view, "[data-role=result]")
    end

    test "is a text when it is only one", %{conn: conn} do
      form = form_fixture(%{ending: "result"})
      {:ok, view, _html} = live(conn, ~p"/f/#{form.token}")
      send_answers(view, %{"name" => "**Ana**"})
      assert check(view) =~ "<strong>Ana</strong>"
    end

    test "does not show why it failed", %{conn: conn} do
      form = form_fixture(%{ending: "result"})
      {:ok, view, _html} = live(conn, ~p"/f/#{form.token}")
      send_answers(view, %{"name" => "Ana"})
      [execution] = Interfaces.list_answers(form)
      {:ok, _} = FlowExecutions.fail_execution(execution, "secret database error")
      send(view.pid, {:check, execution.id})
      assert render(view) =~ "Something went wrong"
      refute render(view) =~ "secret"
    end
  end

  test "a form that is not open does not take answers", %{conn: conn} do
    form = form_fixture()
    {:ok, view, _html} = live(conn, ~p"/f/#{form.token}")
    {:ok, form} = Interfaces.unpublish(form)

    assert send_answers(view, %{"name" => "Ana"}) =~ "This form is closed"
    render_hook(view, "send", %{answers: %{"name" => "Ana"}})
    assert Interfaces.list_answers(form) == []

    {:ok, _view, html} = live(conn, ~p"/f/#{form.token}")
    assert html =~ "This form is closed"

    {:ok, _view, html} = live(conn, ~p"/f/nothing")
    assert html =~ "There is nothing here"
  end

  test "keeps what the person wrote when the limit is reached", %{conn: conn} do
    form = form_fixture(%{hourly_limit: 1})
    {:ok, view, _html} = live(conn, ~p"/f/#{form.token}")
    send_answers(view, %{"name" => "Ana"})
    view |> element("button", "Send another") |> render_click()
    html = send_answers(view, %{"name" => "Leo"})
    assert html =~ "Too many people"
    assert html =~ ~s(value="Leo")
  end

  describe "a form for the project" do
    setup do
      {user, org} = user_and_org_fixture()
      project = project_fixture(%{user: user, org: org})
      place = %{user: user, org: org, project: project}
      %{owner: user, form: form_fixture(Map.merge(place, %{access: "project", title: "Private"}))}
    end

    test "asks to log in, and comes back", %{conn: conn, form: form, owner: owner} do
      {:ok, _view, html} = live(conn, ~p"/f/#{form.token}")
      assert html =~ "Log in to answer it"
      refute html =~ "Private"

      conn = get(conn, ~p"/f/#{form.token}/log-in")
      assert redirected_to(conn) == ~p"/users/log-in"
      assert get_session(conn, :user_return_to) == ~p"/f/#{form.token}"

      {:ok, view, html} = conn |> recycle() |> log_in_user(owner) |> live(~p"/f/#{form.token}")
      assert html =~ "Private"
      send_answers(view, %{"name" => "Ana"})
      email = owner.email
      assert [%{input: %{"submitted_by" => ^email}}] = Interfaces.list_answers(form)
    end

    test "is closed for who is not in the project", %{conn: conn, form: form} do
      {:ok, _view, html} = conn |> log_in_user(user_fixture()) |> live(~p"/f/#{form.token}")
      assert html =~ "Your account cannot see its project"
      refute html =~ "Private"
    end
  end
end
