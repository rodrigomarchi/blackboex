defmodule BlackboexWeb.InterfaceFormLiveTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  alias Blackboex.FlowExecutor
  alias Blackboex.Flows
  alias Blackboex.Interfaces
  alias Blackboex.Tables

  setup [:register_and_log_in_user, :create_org, :create_project]

  setup ctx do
    base = "/orgs/#{ctx.org.slug}/projects/#{ctx.project.slug}"
    place = Map.take(ctx, [:user, :org, :project])
    %{base: base, path: base <> "/forms", place: place}
  end

  defp new_form(ctx, attrs \\ %{}), do: form_fixture(Map.merge(ctx.place, attrs))

  defp answer(form, values, user \\ nil) do
    form = Interfaces.get_by_token(form.token, "form")
    {:ok, %{execution_id: id}} = Interfaces.submit(form, values, user)
    id
  end

  describe "the list" do
    test "without forms, makes one that is ready", ctx do
      {:ok, view, html} = live(ctx.conn, ctx.path)
      assert html =~ "a flow does the rest"

      {:ok, view, _html} =
        view |> element("[data-starter=event]") |> render_click() |> follow_redirect(ctx.conn)

      {:ok, _view, html} =
        view |> form("#start-form") |> render_submit() |> follow_redirect(ctx.conn)

      assert html =~ "Event sign-up"
      assert [%{name: "Guests"}] = Tables.list(ctx.project.id)
    end

    test "makes one from a flow, and only one", ctx do
      flow = flow_fixture(Map.put(ctx.place, :name, "Refunds"))

      for _ <- 1..2 do
        {:ok, view, _html} = live(ctx.conn, ctx.path <> "/new")

        assert view |> form("#start-flow-search", %{search: "nothing"}) |> render_change() =~
                 "No results"

        view |> form("#start-flow-search", %{search: "refu"}) |> render_change()

        {:ok, _view, html} =
          view
          |> element("#start-flow button[phx-value-id='#{flow.id}']")
          |> render_click()
          |> follow_redirect(ctx.conn)

        assert html =~ "Add fields in the flow"
      end

      assert [%{title: "Refunds"}] = Interfaces.list(ctx.project.id, "form")
      {:ok, view, _html} = live(ctx.conn, ctx.path <> "/new")
      assert render_hook(view, "pick_flow", %{id: flow_fixture().id}) =~ "Flow not found."
    end

    test "shows each one, and deletes after asking", ctx do
      form = new_form(ctx, %{title: "Join us"})
      answer(form, %{"name" => "Ana"})
      {:ok, view, html} = live(ctx.conn, ctx.path)

      assert html =~ "Join us"
      assert html =~ "Published"
      assert view |> element("[data-role=total]") |> render() =~ "1"

      assert view |> element("[phx-value-verb=delete]") |> render_click() =~
               "Its link stops working"

      assert view |> element("#confirm-dialog-accept") |> render_click() =~ "Join us deleted."
      assert Interfaces.list(ctx.project.id, "form") == []
    end

    test "does not touch the form of another project", ctx do
      other = form_fixture()
      {:ok, view, _html} = live(ctx.conn, ctx.path)
      html = render_hook(view, "list:ask", %{verb: "delete", id: other.id})
      assert html =~ "It is not here any more."
      assert Interfaces.get_by_token(other.token, "form")
      assert {:error, {:live_redirect, %{to: to}}} = live(ctx.conn, ctx.path <> "/#{other.id}")
      assert to == ctx.path

      assert {:error, {:live_redirect, %{to: ^to}}} =
               live(ctx.conn, ctx.path <> "/#{other.id}/answers")
    end
  end

  describe "the editor" do
    test "changes the form and shows it as people see it", ctx do
      form = new_form(ctx, %{published: false})
      {:ok, view, _html} = live(ctx.conn, ctx.path <> "/#{form.id}")

      view
      |> form("#interface-editor", %{
        form: %{
          title: "Join the club",
          submit_label: "Join",
          fields: %{0 => %{label: "Your name", help: "As in your badge"}, 2 => %{hidden: "true"}}
        }
      })
      |> render_change()

      render_hook(view, "choose", %{field: "color", value: "violet"})
      render_hook(view, "choose", %{field: "look", value: "light"})
      render_hook(view, "choose", %{field: "ending", value: "result"})
      preview = view |> element("[data-role=interface-preview]") |> render()
      assert preview =~ "Join the club"
      assert preview =~ "As in your badge"
      assert preview =~ "look-light"
      refute preview =~ "answers[age]"

      assert view |> element("#interface-editor") |> render_submit() =~ "Saved."

      assert %{title: "Join the club", color: "violet", look: "light", ending: "result"} =
               saved = Interfaces.get(ctx.project.id, "form", form.id)

      assert [%{label: "Your name"}, %{hidden: false}, %{hidden: true}] = Interfaces.fields(saved)
    end

    test "says what is wrong and does not save", ctx do
      form = new_form(ctx)
      {:ok, view, _html} = live(ctx.conn, ctx.path <> "/#{form.id}")

      html =
        view
        |> form("#interface-editor", %{form: %{title: "", hourly_limit: "0"}})
        |> render_change()

      assert html =~ "can&#39;t be blank"
      assert html =~ "must be greater than 0"
      refute view |> element("#interface-editor") |> render_submit() =~ "Saved."
      assert Interfaces.get(ctx.project.id, "form", form.id).title == form.title
    end

    test "publishes with what is on the screen, and stops", ctx do
      form = new_form(ctx, %{published: false})
      {:ok, view, html} = live(ctx.conn, ctx.path <> "/#{form.id}")
      assert html =~ "becomes active too"
      refute_has(view, "[data-role=share]")

      view |> form("#interface-editor", %{form: %{title: "New title"}}) |> render_change()
      view |> element("[data-testid=interface-publish]") |> render_click()
      assert view |> element("[data-role=share]") |> render() =~ "/f/#{form.token}"

      saved = Interfaces.get(ctx.project.id, "form", form.id)
      assert saved.title == "New title"
      assert Interfaces.open?(saved)

      view |> element("[data-testid=interface-unpublish]") |> render_click()
      refute Interfaces.open?(Interfaces.get(ctx.project.id, "form", form.id))
    end

    test "explains a flow that is not ready", ctx do
      form = new_form(ctx, %{published: false, flow: flow_fixture(ctx.place)})
      {:ok, view, _html} = live(ctx.conn, ctx.path <> "/#{form.id}")
      view |> element("[data-testid=interface-publish]") |> render_click()
      assert view |> element("[data-role=publish-error]") |> render() =~ "The flow is not ready"
    end

    test "warns about a field that people write as JSON", ctx do
      schema = [%{"name" => "extra", "type" => "object", "required" => false}]
      form = new_form(ctx, %{payload_schema: schema})
      {:ok, _view, html} = live(ctx.conn, ctx.path <> "/#{form.id}")
      assert html =~ "People have to write JSON"
    end
  end

  describe "the answers" do
    test "appear with what the flow did", ctx do
      form = new_form(ctx, %{access: "project"})
      {:ok, view, html} = live(ctx.conn, ctx.path <> "/#{form.id}/answers")
      assert html =~ "No answers yet"
      assert html =~ "/f/#{form.token}"

      id = answer(form, %{"name" => "Ana", "age" => "31"}, ctx.user)
      FlowExecutor.execute(id)
      send(view.pid, :refresh)
      row = view |> element("[data-role=table-row]") |> render()
      assert row =~ "Ana"
      assert row =~ ctx.user.email

      view |> element("[data-role=table-row] a") |> render_click()
      drawer = view |> element("[data-role=answer-drawer]") |> render()
      assert drawer =~ "The flow ended well"
      assert drawer =~ "31"
      assert drawer =~ "?execution=#{id}"

      view |> element("[data-role=answer-drawer] button[title=Close]") |> render_click()
      refute_has(view, "[data-role=answer-drawer]")
    end

    test "still show when the flow changed after", ctx do
      form = new_form(ctx)
      answer(form, %{"name" => "not a date"})

      date = [%{"name" => "name", "type" => "string", "required" => true}]
      flow = Flows.get_flow(ctx.org.id, form.flow_id)
      set_definition!(flow, linear_definition([], start: %{"payload_schema" => date}))
      {:ok, _} = Interfaces.update(form, %{fields: [%{name: "name", type: "date"}]})

      {:ok, view, _html} = live(ctx.conn, ctx.path <> "/#{form.id}/answers")
      assert view |> element("[data-role=table-row]") |> render() =~ "not a date"
    end

    test "have pages", ctx do
      form = new_form(ctx)
      for n <- 1..51, do: answer(form, %{"name" => "Person #{n}"})
      {:ok, view, _html} = live(ctx.conn, ctx.path <> "/#{form.id}/answers")
      assert render(view) =~ "Page 1 of 2"
      assert view |> element("a", "Next") |> render_click() =~ "Page 2 of 2"
      assert view |> render() |> String.split("data-role=\"table-row\"") |> length() == 2

      {:ok, _view, html} = live(ctx.conn, ctx.path <> "/#{form.id}/answers?page[]=x&answer=y")
      assert html =~ "Page 1 of 2"
    end
  end

  test "the editor of a flow makes its form", ctx do
    flow = active_flow_fixture(ctx.place)
    {:ok, view, _html} = live(ctx.conn, ctx.base <> "/flows/#{flow.id}/edit")
    view |> element("button[phx-click=open_automation_drawer]") |> render_click()

    {:ok, _view, html} =
      view
      |> element("[data-testid=flow-add-form]")
      |> render_click()
      |> follow_redirect(ctx.conn)

    assert html =~ flow.name

    {:ok, view, _html} = live(ctx.conn, ctx.base <> "/flows/#{flow.id}/edit")
    view |> element("button[phx-click=open_automation_drawer]") |> render_click()
    assert view |> element("[data-role=flow-form]") |> render() =~ "Not published"
  end
end
