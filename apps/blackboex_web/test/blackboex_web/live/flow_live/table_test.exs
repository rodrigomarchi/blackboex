defmodule BlackboexWeb.FlowLive.TableTest do
  @moduledoc "The table node in the flow editor, and the tables as tools of the AI node."
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  setup [:register_and_log_in_user, :create_org, :create_flow]

  setup %{org: org, project: project},
    do: %{path: "/orgs/#{org.slug}/projects/#{project.slug}"}

  defp select(ctx, type, data) do
    {:ok, view, _html} = live(ctx.conn, "#{ctx.path}/flows/#{ctx.flow.id}/edit")
    render_hook(view, "node_selected", %{"id" => "n2", "type" => type, "data" => data})
    view
  end

  defp drawer(view), do: view |> element("[data-testid=flow-properties-drawer]") |> render()

  test "without tables, takes the person to create one", ctx do
    view = select(ctx, "table", %{})
    assert_has(view, "a[href='#{ctx.path}/tables/new']")
  end

  describe "table node" do
    setup [:create_table]

    test "chooses the table and what to do", ctx do
      other = table_fixture(%{name: "Of another project"})
      view = select(ctx, "table", %{})
      refute drawer(view) =~ other.name
      refute_has(view, "[role=radiogroup]")

      view |> form("#flow-prop-form-table_id", table_id: ctx.table.id) |> render_change()
      id = ctx.table.id
      assert_push_event(view, "set_node_data", %{data: %{"table_id" => ^id}})
      assert drawer(view) =~ "All of them."

      view |> element("button[value=delete]") |> render_click()
      assert_push_event(view, "set_node_data", %{data: %{"operation" => "delete"}})
      assert drawer(view) =~ "at least one condition"
    end

    test "says which rows", ctx do
      view = select(ctx, "table", %{"table_id" => ctx.table.id, "operation" => "update"})
      view |> element("button[phx-click=add_table_filter]") |> render_click()
      filter = %{"column" => "name", "operator" => "eq", "value" => ""}
      assert_push_event(view, "set_node_data", %{data: %{"filters" => [^filter]}})

      form = "#table-filters-n2"
      view |> form(form, filters: %{"0" => %{column: "age"}}) |> render_change()
      sent = %{"0" => %{operator: "gt", value: "{{input.age}}"}}
      view |> form(form, filters: sent) |> render_change()
      filter = %{"column" => "age", "operator" => "gt", "value" => "{{input.age}}"}
      assert_push_event(view, "set_node_data", %{data: %{"filters" => [^filter]}})

      # By id there is only one condition, and it has no other column of the table
      view |> form(form, filters: %{"0" => %{column: "id"}}) |> render_change()
      refute_has(view, "#{form} option[value=gt]")

      view |> element("button[phx-click=remove_table_filter]") |> render_click()
      assert_push_event(view, "set_node_data", %{data: %{"filters" => []}})
    end

    test "keeps only the values that are filled", ctx do
      view = select(ctx, "table", %{"table_id" => ctx.table.id, "operation" => "insert"})
      assert_has(view, "datalist option[value=paid]")

      values = %{name: "{{input.name}}", email: " ", plan: "paid"}
      view |> form("#table-values-n2", values: values) |> render_change()
      values = %{"name" => "{{input.name}}", "plan" => "paid"}
      assert_push_event(view, "set_node_data", %{data: %{"values" => ^values}})
    end

    test "a column that left the table stays visible in its condition", ctx do
      filter = %{"column" => "city", "operator" => "eq", "value" => "Rio"}
      view = select(ctx, "table", %{"table_id" => ctx.table.id, "filters" => [filter]})
      assert drawer(view) =~ "city (no longer exists)"
    end

    test "has the options of each operation", ctx do
      data = %{"table_id" => ctx.table.id, "operation" => "update"}
      view = select(ctx, "table", data)
      render_click(view, "set_properties_tab", %{"tab" => "advanced"})
      view |> form("#flow-prop-form-insert_missing", insert_missing: "true") |> render_change()
      assert_push_event(view, "set_node_data", %{data: %{"insert_missing" => true}})
      refute_has(view, "#flow-prop-form-undo")
    end
  end

  test "a table is a tool of the AI node", ctx do
    %{table: table} = create_table(ctx)
    view = select(ctx, "ai", %{"instructions" => "Answer"})
    render_click(view, "set_properties_tab", %{"tab" => "tools"})

    view |> element("[data-id='#{table.id}'] [role=checkbox]") |> render_click()
    tool = %{"type" => "table", "id" => table.id, "approval" => false}
    assert_push_event(view, "set_node_data", %{data: %{"tools" => [^tool]}})

    # It only reads until the person allows more, and then a person can be asked first
    choice = "[data-id='#{table.id}'] button[phx-click=toggle_tool_action]"
    switch = "[data-id='#{table.id}'] [phx-click=toggle_tool_approval]"
    refute_has(view, switch)
    view |> element(choice <> "[value=insert]") |> render_click()
    tool = Map.put(tool, "actions", ["find", "insert"])
    assert_push_event(view, "set_node_data", %{data: %{"tools" => [^tool]}})
    assert_has(view, switch)

    view |> element(choice <> "[value=find]") |> render_click()
    # The last one stays
    view |> element(choice <> "[value=insert]") |> render_click()
    assert_has(view, choice <> "[value=insert][aria-checked=true]")
    assert_has(view, choice <> "[value=find][aria-checked=false]")
  end
end
