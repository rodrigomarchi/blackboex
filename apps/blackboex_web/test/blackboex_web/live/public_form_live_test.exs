defmodule BlackboexWeb.PublicFormLiveTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  alias Blackboex.Files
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

    html = send_answers(view, %{"extra" => "{"})
    assert html =~ "Is not valid JSON"
    assert html =~ "Is required"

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

    test "is still there after a reload", %{conn: conn} do
      form = form_fixture(%{ending: "result"})
      {:ok, view, _html} = live(conn, ~p"/f/#{form.token}")
      send_answers(view, %{"name" => "Ana"})
      [%{id: id}] = Interfaces.list_answers(form)
      assert_push_event(view, "form:answer", %{id: ^id})

      {:ok, view, _html} = live(conn, ~p"/f/#{form.token}")
      assert render_hook(view, "resume", %{id: id}) =~ "Working on it"
      assert check(view) =~ "Ana"
      view |> element("button", "Send another") |> render_click()
      assert_push_event(view, "form:answer", %{id: nil})

      # The answer of another form, or nothing
      {:ok, view, _html} = live(conn, ~p"/f/#{form_fixture(%{ending: "result"}).token}")

      for id <- [id, "x"] do
        render_hook(view, "resume", %{id: id})
        assert_has(view, "#public-form")
        assert_push_event(view, "form:answer", %{id: nil})
      end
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

      view |> element("button", "Try again") |> render_click()
      assert_has(view, "#public-form input[value=Ana]")
    end
  end

  test "a form that is not open does not take answers", %{conn: conn} do
    form = form_fixture()
    {:ok, view, _html} = live(conn, ~p"/f/#{form.token}")
    {:ok, form} = Interfaces.unpublish(form)

    # It closed while the person was writing, who can copy the text
    html = send_answers(view, %{"name" => "Ana"})
    assert html =~ "This form just closed"
    assert html =~ ~s(value="Ana")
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
      assert html =~ "Log in to open it"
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

  describe "files" do
    defp receipt_form do
      form_fixture(%{
        ending: "result",
        payload_schema: [
          %{"name" => "who", "type" => "string", "required" => true},
          %{
            "name" => "receipt",
            "type" => "file",
            "required" => true,
            "constraints" => %{"kinds" => ["image"]}
          }
        ]
      })
    end

    defp choose(view, name, content) do
      view
      |> file_input("#public-form", "receipt", [%{name: name, content: content}])
      |> render_upload(name)
    end

    test "stay chosen while something else is wrong, and arrive with the answer", %{conn: conn} do
      form = receipt_form()
      {:ok, view, _html} = live(conn, ~p"/f/#{form.token}")
      assert send_answers(view, %{"who" => "Ana"}) =~ "Is required"

      choose(view, "taxi.png", png())
      render_change(view, "change", %{"_target" => ["receipt"], "answers" => %{"who" => "Ana"}})
      refute render(view) =~ "Is required"
      send_answers(view, %{"who" => ""})
      assert render(view) =~ "Is required"
      assert_has(view, "[data-role=file-name]", "taxi.png")
      assert Files.list(form.flow.project_id) == []

      send_answers(view, %{"who" => "Ana"})

      assert [%{input: %{"receipt" => %{"name" => "taxi.png"} = file}}] =
               Interfaces.list_answers(form)

      # Who has no account sees the result, with a file that opens
      html = check(view)

      [href] =
        html
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("a[data-role=file]")
        |> LazyHTML.attribute("href")

      assert href =~ "/files/#{file["file_id"]}?key="
      assert build_conn() |> get(href) |> response(200) == png()
    end

    test "leave the project when the person takes them out", %{conn: conn} do
      form = receipt_form()
      {:ok, view, _html} = live(conn, ~p"/f/#{form.token}")
      choose(view, "taxi.png", png())
      assert Files.used_space(form.flow.project_id) == byte_size(png())

      view |> element("[aria-label='Remove taxi.png']") |> render_click()
      refute_has(view, "[data-role=file-name]")
      assert Files.used_space(form.flow.project_id) == 0
    end

    test "says what does not fit", %{conn: conn} do
      form = receipt_form()
      {:ok, view, _html} = live(conn, ~p"/f/#{form.token}")
      assert {:error, _reason} = choose(view, "notes.txt", "a")
      assert render(view) =~ "It has to be one of: .png"
      send_answers(view, %{"who" => "Ana"})
      assert Interfaces.list_answers(form) == []

      view |> element("[aria-label='Remove notes.txt']") |> render_click()

      # The name of an image is not enough
      choose(view, "fake.png", "a")
      assert send_answers(view, %{"who" => "Ana"}) =~ "Must be an image"
    end
  end
end
