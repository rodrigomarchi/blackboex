defmodule BlackboexWeb.FlowLive.FilesTest do
  @moduledoc "Files in the flow editor: run by hand, the types of a field and the body of HTTP."
  use BlackboexWeb.ConnCase, async: true

  import Blackboex.Samples.FlowTemplates.Builder, only: [field: 3, field: 4]

  @moduletag :liveview

  alias Blackboex.Files
  alias Blackboex.FlowExecutions

  setup [:register_and_log_in_user, :create_org, :create_flow]

  setup %{conn: conn, org: org, project: project, flow: flow} do
    schema = [
      field("title", "string", true),
      field("receipt", "file", true, %{"kinds" => ["image"]}),
      field("photos", "array", false, %{"item_type" => "file"})
    ]

    start = %{"payload_schema" => schema, "execution_mode" => "sync"}
    definition = linear_definition([{"elixir_code", %{"code" => "input"}}], start: start)
    set_definition!(flow, definition)
    path = "/orgs/#{org.slug}/projects/#{project.slug}/flows/#{flow.id}/edit"
    {:ok, view, _html} = live(conn, path)
    %{view: view}
  end

  defp click(view, selector), do: view |> element(selector) |> render_click()

  defp choose(view, field, name, content) do
    view
    |> file_input("#run-form", field, [%{name: name, content: content}])
    |> render_upload(name)
  end

  defp select(view, type, data),
    do: render_hook(view, "node_selected", %{"id" => "n2", "type" => type, "data" => data})

  describe "run by hand" do
    setup %{view: view} do
      render_click(view, "open_run_drawer")
      :ok
    end

    defp run(view, title),
      do: view |> form("#run-form", %{"answers[title]" => title}) |> render_submit()

    test "sends the chosen files with the rest of the input", ctx do
      assert_has(ctx.view, "#run-title[value=example]")
      choose(ctx.view, "receipt", "taxi.png", png())
      choose(ctx.view, "photos", "a.pdf", pdf())
      run(ctx.view, "Taxi")
      wait_until(ctx.view, "[data-testid=flow-execution-status]")

      [execution] = FlowExecutions.list_executions_for_flow(ctx.flow.id)
      assert %{"title" => "Taxi", "receipt" => receipt, "photos" => [photo]} = execution.input
      assert %{name: "taxi.png", source: "person"} = Files.get(ctx.project.id, receipt["file_id"])
      assert photo["type"] == "application/pdf"
      assert_has(ctx.view, "[data-role=file]", "taxi.png")

      # To run it again, all of it is still there
      render_click(ctx.view, "open_run_drawer")
      assert_has(ctx.view, "#run-title[value=Taxi]")
      assert_has(ctx.view, "#run-form [data-role=file]", "a.pdf")
      choose(ctx.view, "photos", "b.pdf", pdf())
      run(ctx.view, "Taxi 2")

      wait_until(ctx.view, "[data-testid=flow-executions-drawer] [title='Open b.pdf']")
      again = FlowExecutions.list_executions_for_flow(ctx.flow.id)
      again = Enum.find(again, &(&1.input["title"] == "Taxi 2"))
      assert again.input["receipt"] == receipt
      assert ["a.pdf", "b.pdf"] = Enum.map(again.input["photos"], & &1["name"])
    end

    test "what is wrong is next to its field, and nothing runs", ctx do
      run(ctx.view, "")
      assert_has(ctx.view, "#run-title-error", "Is required")
      assert_has(ctx.view, "#run-receipt-error", "Is required")
      assert FlowExecutions.list_executions_for_flow(ctx.flow.id) == []
    end

    test "a chosen file can be taken out", ctx do
      choose(ctx.view, "receipt", "taxi.png", png())
      assert_has(ctx.view, "[data-role=chosen-file]", "taxi.png")
      click(ctx.view, "[data-role=chosen-file] button")
      refute_has(ctx.view, "[data-role=chosen-file]")
    end
  end

  test "a field of files says which kinds it takes", %{view: view} do
    select(view, "start", %{"payload_schema" => [field("photo", "file", true)]})
    render_click(view, "set_properties_tab", %{"tab" => "payload_schema"})
    kind = &"button[phx-value-prop=kinds][value=#{&1}]"

    click(view, kind.("image"))
    click(view, kind.("pdf"))
    assert_has(view, "#{kind.("image")}[aria-pressed=true]")
    click(view, kind.("image"))
    assert_has(view, "#{kind.("image")}[aria-pressed=false]")
    assert_has(view, "#{kind.("pdf")}[aria-pressed=true]")

    assert_push_event(view, "set_node_data", %{
      data: %{"payload_schema" => [%{"constraints" => c}]}
    })

    assert c["kinds"] in [["image"], ["image", "pdf"], ["pdf"]]
  end

  test "an HTTP step sends a text, a file or a form", %{view: view} do
    select(view, "http_request", %{"method" => "POST", "url" => "http://api.test"})
    assert_has(view, "[data-role=http-body] [id$=body_template]")

    click(view, "[data-role=http-body] [value=file]")
    assert_has(view, "[data-role=http-body] [data-testid=flow-prop-body_file]")

    click(view, "[data-role=http-body] [value=form]")
    click(view, "[phx-click=add_body_part]")
    click(view, "[phx-click=add_body_part]")

    parts = %{
      "0" => %{"name" => "title", "value" => "{{input.title}}"},
      "1" => %{"name" => "file", "value" => "{{input.receipt}}"}
    }

    view |> element("[id^=body-parts]") |> render_change(%{"rows" => parts})
    click(view, "[phx-click=remove_body_part][phx-value-index='0']")
    assert_has(view, "[data-role=body_part] input[value='{{input.receipt}}']")
    refute_has(view, "[data-role=body_part] input[value='{{input.title}}']")
  end

  test "an HTTP step has headers, with a name and a value", %{view: view} do
    select(view, "http_request", %{"url" => "http://api.test", "headers" => %{"x-b" => "2"}})
    click(view, "[phx-click=add_header]")

    rows = %{
      "0" => %{"name" => " x-a ", "value" => "{{input.customer}}"},
      "1" => %{"name" => "x-b", "value" => "2"}
    }

    view |> element("form[id^=headers]") |> render_change(%{"rows" => rows})
    headers = %{"x-a" => "{{input.customer}}", "x-b" => "2"}
    assert_push_event(view, "set_node_data", %{data: %{"headers" => ^headers}})

    click(view, "[phx-click=remove_header][phx-value-index='1']")
    assert_has(view, "[data-role=header] input[value=x-a]")
    refute_has(view, "[data-role=header] input[value=x-b]")
  end
end
