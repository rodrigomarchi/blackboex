defmodule BlackboexWeb.FlowLive.AiTest do
  @moduledoc "The AI and approval nodes in the flow editor, and their steps in the history."
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  alias Blackboex.Apis
  alias Blackboex.FlowExecutions

  setup [:register_and_log_in_user, :create_org, :create_flow]

  setup %{org: org, project: project},
    do: %{path: "/orgs/#{org.slug}/projects/#{project.slug}"}

  defp open(ctx) do
    {:ok, view, _html} = live(ctx.conn, "#{ctx.path}/flows/#{ctx.flow.id}/edit")
    view
  end

  defp select(view, type, data),
    do: render_hook(view, "node_selected", %{"id" => "n2", "type" => type, "data" => data})

  defp tab(view, name), do: render_click(view, "set_properties_tab", %{"tab" => name})
  defp row(id), do: "[data-role=permission][data-id='#{id}']"

  describe "AI node" do
    test "says that the project has no AI integration", ctx do
      view = open(ctx)
      select(view, "ai", %{"instructions" => "Answer"})
      assert_has(view, "[data-testid=flow-properties-drawer] a[href*='integrations']")
    end

    test "chooses its tools, and which ones need a person", ctx do
      api = api_fixture(%{user: ctx.user, org: ctx.org, name: "Refund"})
      {:ok, api} = Apis.update_api(api, %{status: "compiled"})
      draft = api_fixture(%{user: ctx.user, org: ctx.org, name: "Draft"})
      other = flow_fixture(%{user: ctx.user, org: ctx.org, name: "Notify"})

      view = open(ctx)
      select(view, "ai", %{"instructions" => "Answer"})
      tab(view, "tools")

      assert_has(view, row(other.id), "Notify")
      refute_has(view, row(ctx.flow.id))
      refute_has(view, row(draft.id))
      refute_has(view, "#{row(api.id)} [role=switch]")

      view |> element("#{row(api.id)} [role=checkbox]") |> render_click()
      assert_has(view, "#{row(api.id)} [role=checkbox][aria-checked=true]")
      assert_has(view, "#{row(api.id)} [role=switch][aria-checked=false]")

      view |> element("#{row(api.id)} [role=switch]") |> render_click()
      tool = %{"type" => "api", "id" => api.id, "approval" => true}
      assert_push_event(view, "set_node_data", %{id: "n2", data: %{"tools" => [^tool]}})

      view |> element("#{row(api.id)} [role=checkbox]") |> render_click()
      assert_push_event(view, "set_node_data", %{data: %{"tools" => []}})
    end

    test "a tool that no longer exists can be removed", ctx do
      id = Ecto.UUID.generate()
      view = open(ctx)
      select(view, "ai", %{"tools" => [%{"type" => "api", "id" => id}]})
      tab(view, "tools")

      assert_has(view, row(id), "No longer exists")
      view |> element("#{row(id)} [role=checkbox]") |> render_click()
      refute_has(view, row(id))
    end

    test "has nothing to offer in an empty project", ctx do
      view = open(ctx)
      select(view, "ai", %{})
      assert tab(view, "tools") =~ "no other flow and no compiled API"
    end

    test "answers with fields", ctx do
      view = open(ctx)
      select(view, "ai", %{})
      tab(view, "answer")

      view
      |> element("button[phx-value-answer_format=fields], button[value=fields]")
      |> render_click()

      assert_push_event(view, "set_node_data", %{data: %{"answer_format" => "fields"}})
      assert has_element?(view, "[data-testid=flow-properties-drawer]", "Answer Fields")
    end

    test "a number that was removed uses the default", ctx do
      view = open(ctx)
      select(view, "ai", %{"max_turns" => 5})
      tab(view, "advanced")

      render_hook(view, "update_node_data", %{"field" => "max_turns", "value" => "12"})
      assert_push_event(view, "set_node_data", %{data: %{"max_turns" => 12}})
      render_hook(view, "update_node_data", %{"field" => "max_turns", "value" => ""})
      assert_push_event(view, "set_node_data", %{data: %{"max_turns" => nil}})
    end
  end

  test "the approval node asks for a question and a time", ctx do
    view = open(ctx)
    select(view, "approval", %{"title" => "Refund?", "expires_in_hours" => 48})

    assert_has(view, "[data-testid=flow-prop-title][value='Refund?']")
    assert_has(view, "[data-testid=flow-prop-expires_in_hours][value='48']")
    assert_has(view, "[data-testid=flow-prop-message]")
  end

  describe "history" do
    test "shows each step of the AI", ctx do
      run = flow_execution_fixture(%{flow: ctx.flow, user: ctx.user, org: ctx.org})
      node = node_execution_fixture(%{flow_execution: run, node_id: "n2", node_type: "ai"})

      FlowExecutions.add_steps(node.id, [
        %{
          kind: "model",
          status: "completed",
          text: "I will look",
          input_tokens: 9,
          cost_micros: 30_000
        },
        %{
          kind: "tool",
          status: "completed",
          name: "api_price",
          arguments: %{"sku" => "A1"},
          result: %{"unit_price" => 42},
          duration_ms: 12
        },
        %{kind: "tool", status: "failed", name: "flow_send", error: "It broke"},
        %{kind: "answer", status: "completed", result: %{"kind" => "refund"}}
      ])

      {:ok, view, _html} =
        live(ctx.conn, "#{ctx.path}/flows/#{ctx.flow.id}/edit?execution=#{run.id}")

      render_click(view, "toggle_exec_node", %{"node-id" => "n2"})
      html = view |> element("[data-role=ai-steps]") |> render()

      for text <- ["I will look", "api_price", "Unit price", "42", "It broke", "refund"],
          do: assert(html =~ text)

      assert html =~ "9 tokens"
      assert html =~ "$0.03"
      assert_has(view, "[data-role=ai-step][data-kind=tool][data-status=failed]", "flow_send")
    end

    test "links to what waits for a person", ctx do
      approval = approval_fixture(%{user: ctx.user, org: ctx.org})
      run = approval.flow_execution

      {:ok, view, _html} =
        live(ctx.conn, "#{ctx.path}/flows/#{run.flow_id}/edit?execution=#{run.id}")

      assert_has(view, "[data-role=execution-asks][href='#{ctx.path}/approvals']")
    end
  end
end
