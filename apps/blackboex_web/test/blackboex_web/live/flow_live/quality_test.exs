defmodule BlackboexWeb.FlowLive.QualityTest do
  # The client of objects is the same for all the processes
  use BlackboexWeb.ConnCase, async: false

  alias Blackboex.Quality

  @moduletag :liveview

  setup [:register_and_log_in_user, :create_org, :create_project]

  setup %{user: user, org: org, project: project} do
    code = ~S|%{"reply" => "Sorry, it is late", "price" => state["http_response"]["body"]}|

    flow =
      %{user: user, org: org, project: project, name: "Support"}
      |> flow_fixture()
      |> set_definition!(
        linear_definition([
          {"http_request",
           %{"name" => "Ask price", "method" => "GET", "url" => "https://price.example"}},
          {"elixir_code", %{"name" => "Write", "code" => code}}
        ])
      )

    %{flow: flow, base: "/orgs/#{org.slug}/projects/#{project.slug}/flows/#{flow.id}"}
  end

  defp price(value), do: %{"n2" => %{"body" => value}}

  defp case_attrs(c, attrs) do
    Map.merge(
      %{
        flow: c.flow,
        name: "Late order",
        input: %{"name" => "Ana"},
        answers: price(10),
        checks: [%{kind: "has", field: "reply", value: "sorry"}]
      },
      attrs
    )
  end

  defp drain, do: Oban.drain_queue(queue: :quality)

  describe "cases" do
    test "the first one is written, with its checks and what the outside answers", c do
      {:ok, view, html} = live(c.conn, "#{c.base}/quality")
      assert html =~ "Know if a change made the answers better"

      {:ok, view, _html} =
        view
        |> element("[data-testid=quality-first-case]")
        |> render_click()
        |> follow_redirect(c.conn)

      view |> element("button[phx-value-kind=has]") |> render_click()
      view |> element("button[phx-value-kind=ran]") |> render_click()
      view |> element("button[phx-value-kind=ai]") |> render_click()
      render_click(view, "remove_check", %{"index" => "2"})

      view |> element("[data-key=n2] button", "Write its answer") |> render_click()
      render_hook(view, "json", %{"field" => "answer:n2", "value" => ~s|{"body": 7|})
      render_hook(view, "json", %{"field" => "input", "value" => ~s|{"name": "Bia"}|})

      form = %{
        "name" => "Bia asks",
        "checks" => %{
          "0" => %{"kind" => "has", "field" => "reply", "value" => "Bia"},
          "1" => %{"kind" => "ran", "value" => "n3"}
        }
      }

      html = view |> form("#case-form", %{"case" => form}) |> render_submit()
      assert html =~ "This is not valid JSON."

      render_hook(view, "json", %{"field" => "answer:n2", "value" => ~s|{"body": 7}|})

      {:ok, _view, html} =
        view
        |> form("#case-form", %{"case" => form})
        |> render_submit()
        |> follow_redirect(c.conn)

      assert html =~ "Bia asks"

      assert [%{input: %{"name" => "Bia"}, answers: %{"n2" => %{"body" => 7}}} = saved] =
               Quality.list_cases(c.flow)

      assert [{"has", "reply", "Bia"}, {"ran", _none, "n3"}] =
               Enum.map(saved.checks, &{&1.kind, &1.field, &1.value})
    end

    test "says what is missing", c do
      {:ok, view, _html} = live(c.conn, "#{c.base}/quality/new")

      html = view |> form("#case-form", %{"case" => %{"name" => "Empty"}}) |> render_submit()
      assert html =~ "Say what a good answer has."

      view |> element("button[phx-value-kind=at_least]") |> render_click()
      checks = %{"0" => %{"kind" => "at_least", "field" => "price", "value" => "ten"}}
      html = view |> form("#case-form", %{"case" => %{"checks" => checks}}) |> render_submit()
      assert html =~ "Must be a number"

      # A step is not a number, so the value starts again
      checks = %{"0" => %{"kind" => "ran"}}
      view |> form("#case-form", %{"case" => %{"checks" => checks}}) |> render_change()
      assert_has(view, "select[name='case[checks][0][value]'] option[selected][value=n2]")
    end

    test "starts from a run of the history", c do
      execution =
        ended_execution_fixture(%{
          flow: c.flow,
          definition: c.flow.definition,
          input: %{"name" => "Caio"}
        })

      {:ok, view, _html} = live(c.conn, "#{c.base}/edit?execution=#{execution.id}")

      {:ok, view, html} =
        view
        |> element("[data-testid=flow-make-test]")
        |> render_click()
        |> follow_redirect(c.conn)

      assert_has(view, "[data-role=from-execution]")
      assert html =~ "Caio"
    end

    test "is changed and deleted", c do
      test_case = quality_case_fixture(case_attrs(c, %{}))
      {:ok, view, _html} = live(c.conn, "#{c.base}/quality/#{test_case.id}")

      {:ok, view, html} =
        view
        |> form("#case-form", %{"case" => %{"name" => "Very late order"}})
        |> render_submit()
        |> follow_redirect(c.conn)

      assert html =~ "Very late order"

      {:ok, view, _html} =
        view |> element("a", "Edit") |> render_click() |> follow_redirect(c.conn)

      view |> element("[data-testid=case-delete]") |> render_click()
      render_click(view, "delete")
      assert_redirect(view, "#{c.base}/quality")
      assert Quality.list_cases(c.flow) == []
    end

    test "of another project are not found", c do
      other = flow_fixture(%{})
      flows = String.replace(c.base, "/#{c.flow.id}", "")
      test_case = quality_case_fixture(%{flow: other})

      for path <- ["#{other.id}/quality", "nope/quality", "#{c.flow.id}/quality/#{test_case.id}"] do
        assert {:error, {:live_redirect, %{to: ^flows}}} = live(c.conn, "#{flows}/#{path}")
      end
    end
  end

  describe "a run" do
    test "shows how good the answers are, and what changed since the one before", c do
      quality_case_fixture(case_attrs(c, %{}))
      cheap = %{kind: "at_most", field: "price", value: "5"}
      quality_case_fixture(case_attrs(c, %{name: "Cheap", checks: [cheap]}))
      quality_case_fixture(case_attrs(c, %{name: "No price", answers: %{}}))

      {:ok, view, _html} = live(c.conn, "#{c.base}/quality")
      view |> element("[data-testid=quality-run]") |> render_click()
      assert_has(view, "[data-testid=quality-run][disabled]", "Running")

      drain()

      assert_has(view, "[data-role=quality-score]", "good answers")
      assert_has(view, "[data-name='Late order'] [data-status=passed]")
      assert_has(view, "[data-name=Cheap] [data-status=failed]")
      assert_has(view, "[data-name='No price'] [data-status=error]")

      view |> element("[data-name='No price'] > a") |> render_click()
      assert_has(view, "[data-role=case-detail]", "Ask price")

      set_definition!(
        c.flow,
        linear_definition([{"elixir_code", %{"code" => ~S|%{"reply" => "No", "price" => 1}|}}])
      )

      {:ok, view, _html} = live(c.conn, "#{c.base}/quality")
      view |> element("[data-testid=quality-run]") |> render_click()
      drain()

      assert_has(view, "[data-name='Late order'] [data-change=worse]")
      assert_has(view, "[data-name=Cheap] [data-change=better]")

      view |> element("[data-name='Late order'] > a") |> render_click()
      assert_has(view, "[data-role=case-detail]", "The run before answered")

      {:ok, view, _html} =
        view |> element("a", "See each step") |> render_click() |> follow_redirect(c.conn)

      assert_has(view, "[data-role=execution-case]")
      refute_has(view, "[data-testid=flow-make-test]")
      refute_has(view, "[data-testid=flow-run-again]")
    end

    test "says that an AI is missing", c do
      quality_case_fixture(case_attrs(c, %{checks: [%{kind: "ai", value: "It is polite"}]}))
      {:ok, view, _html} = live(c.conn, "#{c.base}/quality")
      assert render(view) =~ "These tests need an AI"
    end

    test "is only for who can change the flow", c do
      quality_case_fixture(case_attrs(c, %{}))
      viewer = user_fixture()
      project_membership_fixture(%{project: c.project, user: viewer, role: :viewer})
      org_member_fixture(%{org: c.org, user: viewer, role: :member})

      {:ok, view, _html} = c.conn |> log_in_user(viewer) |> live("#{c.base}/quality")
      render_click(view, "run")
      assert Quality.list_runs(c.flow) == []
    end
  end
end
