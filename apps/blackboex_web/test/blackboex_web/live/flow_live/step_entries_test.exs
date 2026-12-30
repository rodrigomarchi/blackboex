defmodule BlackboexWeb.FlowLive.StepEntriesTest do
  @moduledoc "What the panel of a step says when more than one step comes to it."
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  setup :register_and_log_in_user

  setup ctx do
    org = org_fixture(%{user: ctx.user})
    options = %{user: ctx.user, org: org, template_id: "order_quote"}
    flow = flow_from_template_fixture(options)
    {:ok, view, _html} = live(ctx.conn, flow_editor(flow))
    %{flow: flow, view: view}
  end

  defp select(view, id, params \\ %{}) do
    node = %{"id" => id, "type" => "elixir_code", "data" => %{}}
    render_hook(view, "node_selected", Map.merge(node, params))
  end

  test "steps that run at the same time have a name for each result", %{view: view} do
    select(view, "5")
    assert_has(view, "[data-role=step-entries][data-arrives=many]", "3 steps come here")
    assert_has(view, "[data-role=step-entries] li", "Price of Delivery")
    assert_has(view, "[data-role=step-entries] li", "{{input.n3}}")
  end

  test "after a decision the input is the result of one", %{view: view} do
    select(view, "8", %{"type" => "end"})
    assert_has(view, "[data-role=step-entries][data-arrives=one]", "2 steps come here")
    refute_has(view, "[data-role=step-entries]", "{{input.n6}}")
  end

  test "with one step before there is nothing to say", %{view: view} do
    select(view, "2")
    assert_has(view, "[data-testid=flow-properties-drawer]")
    refute_has(view, "[data-role=step-entries]")
  end

  test "uses the connections of the canvas, before they are saved", ctx do
    definition =
      update_in(ctx.flow.definition["edges"], &Enum.reject(&1, fn e -> e["target"] == "n5" end))

    select(ctx.view, "5", %{"definition" => definition})
    refute_has(ctx.view, "[data-role=step-entries]")
  end
end
