defmodule BlackboexWeb.FlowLive.KnowledgeTest do
  @moduledoc "The step that searches documents in the flow editor, and the documents as a tool of the AI."
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  setup [:register_and_log_in_user, :create_org, :create_flow]

  test "without documents, takes the person to create a collection", ctx do
    view = open_step(ctx.conn, ctx.flow, "knowledge", %{})
    assert_has(view, "a[href='#{project_url(ctx.flow, "/knowledge/new")}']")
  end

  test "chooses the documents and the question", ctx do
    %{id: id} = collection_fixture(%{project: ctx.project})
    view = open_step(ctx.conn, ctx.flow, "knowledge", %{})
    view |> form("#flow-prop-form-collection_id", collection_id: id) |> render_change()
    assert_push_event(view, "set_node_data", %{data: %{"collection_id" => ^id}})
    assert_has(view, "a[href='#{project_url(ctx.flow, "/knowledge/#{id}")}']")

    view |> form("#flow-prop-form-query", query: "{{input.question}}") |> render_change()
    assert_push_event(view, "set_node_data", %{data: %{"query" => "{{input.question}}"}})
  end

  test "is a tool of the AI, which never needs a person", ctx do
    collection = collection_fixture(%{project: ctx.project, name: "Manuals"})
    view = open_step(ctx.conn, ctx.flow, "ai", %{})
    view |> element("[role=tablist] button, button", "Tools") |> render_click()

    row = "[data-role=permission][data-id='#{collection.id}']"
    view |> element("#{row} button") |> render_click()

    assert_push_event(view, "set_node_data", %{
      data: %{"tools" => [%{"type" => "knowledge", "approval" => false}]}
    })

    refute_has(view, "#{row} [role=switch]")
  end
end
