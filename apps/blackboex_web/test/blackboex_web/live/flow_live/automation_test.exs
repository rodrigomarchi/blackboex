defmodule BlackboexWeb.FlowLive.AutomationTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  alias Blackboex.FlowExecutions
  alias Blackboex.Flows

  setup [:register_and_log_in_user, :create_org, :create_active_flow]

  setup %{org: org, project: project},
    do: %{path: "/orgs/#{org.slug}/projects/#{project.slug}"}

  defp open(ctx) do
    {:ok, view, _html} = live(ctx.conn, "#{ctx.path}/flows/#{ctx.flow.id}/edit")
    view |> element("[data-testid=flow-action-automation]") |> render_click()
    view
  end

  test "a flow without schedules offers one", ctx do
    view = open(ctx)

    assert_has(
      view,
      "a[data-testid=flow-add-schedule][href='#{ctx.path}/schedules/new?flow=#{ctx.flow.id}']"
    )

    view |> element("[phx-click=close_automation_drawer]") |> render_click()
    refute_has(view, "[data-testid=flow-automation-drawer]")
  end

  test "lists the schedules of the flow", ctx do
    schedule = flow_schedule_fixture(%{flow: ctx.flow, cron: "0 9 * * 1"})
    view = open(ctx)

    link = "[data-role=flow-schedule][href='#{ctx.path}/schedules/#{schedule.id}/edit']"
    assert view |> element(link) |> render() =~ "Every Monday at 09:00"
  end

  test "chooses the flow that runs when this one fails", ctx do
    other = flow_fixture(%{user: ctx.user, org: ctx.org, name: "Warn the team"})
    view = open(ctx)
    form = element(view, "#flow-error-flow-form")

    render_change(form, %{"error_flow_id" => other.id})
    assert Flows.get_flow(ctx.org.id, ctx.flow.id).error_flow_id == other.id

    render_change(form, %{"error_flow_id" => ""})
    assert Flows.get_flow(ctx.org.id, ctx.flow.id).error_flow_id == nil
  end

  test "only offers what this flow, and the others, can do", ctx do
    asks = [%{"name" => "city", "type" => "string", "required" => true}]
    definition = linear_definition([], start: %{"payload_schema" => asks})
    place = %{user: ctx.user, org: ctx.org}
    other = set_definition!(flow_fixture(Map.put(place, :name, "Weather")), definition)

    view = open(ctx)
    assert_has(view, "[data-testid=flow-add-chat]:not([disabled])")
    refute_has(view, "[data-testid=flow-error-flow] option[value='#{other.id}']")

    view = open(%{ctx | flow: other})
    assert_has(view, "[data-testid=flow-add-chat][disabled]")
    assert_has(view, "[data-testid=flow-add-form]:not([disabled])")
    assert_has(view, "[data-testid=flow-error-flow] option[value='#{ctx.flow.id}']")
  end

  describe "the address for other systems" do
    test "shows the secret only when somebody asks", ctx do
      view = open(ctx)
      assert render(view) =~ "/webhooks/flows/#{ctx.org.id}/#{ctx.project.id}/#{ctx.flow.slug}"
      refute render(view) =~ ctx.flow.webhook_secret

      view |> element("[data-testid=flow-webhook-show]") |> render_click()
      assert_has(view, "[data-testid=flow-webhook-secret][value='#{ctx.flow.webhook_secret}']")
    end

    test "uses the secret of the other system, or creates another", ctx do
      view = open(ctx)
      view |> element("[data-testid=flow-webhook-show]") |> render_click()
      form = element(view, "#flow-webhook-form")

      render_submit(form, %{"secret" => "whsec_from_the_other"})
      assert Flows.get_flow(ctx.org.id, ctx.flow.id).webhook_secret == "whsec_from_the_other"

      assert render_submit(form, %{"secret" => "short"}) =~ "from 16 to 500"
      assert Flows.get_flow(ctx.org.id, ctx.flow.id).webhook_secret == "whsec_from_the_other"

      view |> element("[phx-value-action=new_webhook_secret]") |> render_click()
      assert Flows.get_flow(ctx.org.id, ctx.flow.id).webhook_secret == "whsec_from_the_other"
      view |> element("#confirm-dialog-accept") |> render_click()
      refute Flows.get_flow(ctx.org.id, ctx.flow.id).webhook_secret == "whsec_from_the_other"
    end
  end

  test "opens a step of a past run", ctx do
    run = flow_execution_fixture(%{flow: ctx.flow, user: ctx.user, org: ctx.org})
    node_execution_fixture(%{flow_execution: run, node_id: "n1"})
    path = "#{ctx.path}/flows/#{ctx.flow.id}/edit?execution=#{run.id}"
    {:ok, view, _html} = live(ctx.conn, path)
    assert_push_event(view, "load_execution_view", %{nodes: [%{id: "n1"}]})

    # The code of the canvas loads after the page and asks again
    render_hook(view, "canvas_opened", %{})
    assert_push_event(view, "load_execution_view", %{nodes: [%{id: "n1"}]})

    render_click(view, "toggle_exec_node", %{"node-id" => "n1"})
    assert_has(view, "[data-testid=flow-executions-drawer]")
  end

  test "says which steps were undone, and why one was not", ctx do
    run = flow_execution_fixture(%{flow: ctx.flow, user: ctx.user, org: ctx.org})
    node_execution_fixture(%{flow_execution: run, node_id: "n1"})
    FlowExecutions.undo_node_execution(run.id, "n1", {:error, "HTTP 403: no"})

    {:ok, view, _html} =
      live(ctx.conn, "#{ctx.path}/flows/#{ctx.flow.id}/edit?execution=#{run.id}")

    assert_has(view, "[data-role=undone]", "Not undone")
    assert render_click(view, "toggle_exec_node", %{"node-id" => "n1"}) =~ "HTTP 403: no"
  end

  test "a field of the payload becomes required with a click", ctx do
    {:ok, view, _html} = live(ctx.conn, "#{ctx.path}/flows/#{ctx.flow.id}/edit")

    render_hook(view, "node_selected", %{
      "id" => "n1",
      "type" => "start",
      "data" => %{"payload_schema" => [%{"name" => "email", "type" => "string"}]}
    })

    render_click(view, "set_properties_tab", %{"tab" => "payload_schema"})

    # The browser sends the attribute `value` of a button, never `phx-value-value`
    assert_has(view, "button[phx-value-prop=required][value=true]")
    view |> element("button[phx-value-prop=required]") |> render_click()
    assert_has(view, "button[phx-value-prop=required][value=false]")
  end
end
