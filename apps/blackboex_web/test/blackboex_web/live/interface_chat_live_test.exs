defmodule BlackboexWeb.InterfaceChatLiveTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  alias Blackboex.FlowExecutor
  alias Blackboex.Interfaces
  alias Blackboex.Samples.FlowTemplates.Builder

  setup [:register_and_log_in_user, :create_org, :create_project]

  setup ctx do
    base = "/orgs/#{ctx.org.slug}/projects/#{ctx.project.slug}"
    %{base: base, path: base <> "/chats", place: Map.take(ctx, [:user, :org, :project])}
  end

  defp new_chat(ctx, attrs \\ %{}), do: chat_fixture(Map.merge(ctx.place, attrs))

  defp talk(chat, id, text) do
    {:ok, id} = Interfaces.send_message(chat, id, %{text: text, uploads: []}, nil)
    FlowExecutor.execute(List.last(Interfaces.turns(chat, id)).id)
    id
  end

  test "without chats, makes one that is ready and says that it needs AI", ctx do
    {:ok, view, html} = live(ctx.conn, ctx.path)
    assert html =~ "Talk with people"

    {:ok, view, _html} =
      view |> element("[data-starter=support]") |> render_click() |> follow_redirect(ctx.conn)

    {:ok, view, _html} =
      view |> form("#start-form") |> render_submit() |> follow_redirect(ctx.conn)

    assert_has(view, "[data-role=missing-ai] a[href='#{ctx.base}/settings/integrations']")
    preview = view |> element("[data-role=interface-preview]") |> render()
    assert preview =~ "What can I help you with?"
    assert preview =~ "How do I return a product?"

    assert view |> element("[data-role=interface-data]") |> render() =~ "3 rows"

    llm_integration_fixture(%{project: ctx.project})
    [chat] = Interfaces.list(ctx.project.id, "chat")
    {:ok, view, _html} = live(ctx.conn, ctx.path <> "/#{chat.id}")
    refute_has(view, "[data-role=missing-ai]")
  end

  test "starts from a flow that can answer a message", ctx do
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    refute render(view) =~ "use a flow that you have"

    flow = flow_fixture(Map.put(ctx.place, :name, "Answers anything"))
    asks = flow_fixture(Map.put(ctx.place, :name, "Asks for a name"))

    start = %{"payload_schema" => [%{"name" => "name", "type" => "string", "required" => true}]}
    set_definition!(asks, linear_definition([], start: start))

    {:ok, view, _html} = live(ctx.conn, ctx.path)

    {:ok, view, html} =
      view
      |> element("a", "use a flow that you have")
      |> render_click()
      |> follow_redirect(ctx.conn)

    assert html =~ "Answers anything"
    refute html =~ "Asks for a name"
    assert render_hook(view, "pick_flow", %{id: asks.id}) =~ "Flow not found."

    assert {:error, {:live_redirect, %{to: to}}} =
             view |> element("#start-flow button[phx-value-id='#{flow.id}']") |> render_click()

    [chat] = Interfaces.list(ctx.project.id, "chat")
    assert to == ctx.path <> "/#{chat.id}"
  end

  test "the list shows how much each one is used", ctx do
    chat = new_chat(ctx, %{title: "Help desk"})
    form_fixture(Map.put(ctx.place, :title, "A form"))
    chat |> talk(nil, "One") |> then(&talk(chat, &1, "Two"))
    {:ok, view, html} = live(ctx.conn, ctx.path)
    assert html =~ "Help desk"
    refute html =~ "A form"
    assert view |> element("[data-role=total]") |> render() =~ "2"
    assert_has(view, "a[href='#{ctx.path}/#{chat.id}/conversations']")

    # A form is not a chat
    [form] = Interfaces.list(ctx.project.id, "form")
    assert {:error, {:live_redirect, %{to: to}}} = live(ctx.conn, ctx.path <> "/#{form.id}")
    assert to == ctx.path

    assert {:error, {:live_redirect, %{to: ^to}}} =
             live(ctx.conn, ctx.path <> "/#{chat_fixture().id}/conversations")
  end

  test "goes inside the sites that somebody chooses", ctx do
    chat = new_chat(ctx, %{published: false})
    {:ok, view, _html} = live(ctx.conn, ctx.path <> "/#{chat.id}")
    embed = fn -> view |> element("[data-role=embed]") |> render() end
    assert embed.() =~ "data-page=&quot;#{chat.token}&quot;"
    refute embed.() =~ "Try it in a site"
    refute_has(view, "[data-role=site-preview]")

    change = &render_change(element(view, "#interface-editor"), %{form: %{sites: &1}})
    change.(["not a site"])
    assert embed.() =~ "https://not a site is not the address of a site"
    change.(["https://Shop.example/products"])
    assert view |> element("[data-role=site-preview]") |> render() =~ "https://shop.example"
    view |> element("[data-testid=interface-publish]") |> render_click()
    assert embed.() =~ "/embed/#{chat.token}/site"
    assert %{sites: ["https://shop.example"]} = Interfaces.get(ctx.project.id, "chat", chat.id)

    change.([""])
    view |> element("#interface-editor") |> render_submit()
    assert %{sites: []} = Interfaces.get(ctx.project.id, "chat", chat.id)

    # One for the project needs a login
    render_click(view, "choose", %{"field" => "access", "value" => "project"})
    refute_has(view, "[data-role=embed]")
  end

  test "the editor changes how it starts, and publishes", ctx do
    chat = new_chat(ctx, %{published: false})
    {:ok, view, _html} = live(ctx.conn, ctx.path <> "/#{chat.id}")

    html =
      render_change(element(view, "#interface-editor"), %{
        form: %{greeting: "Good morning", suggestions: ["", "Prices?", "", ""]}
      })

    # The text stays where the person writes it
    assert [_, "", "Prices?" | _] =
             html
             |> LazyHTML.from_fragment()
             |> LazyHTML.query("[data-role=suggestions-editor] input")
             |> LazyHTML.attribute("value")
             |> then(&[nil | &1])

    preview = view |> element("[data-role=interface-preview]") |> render()
    assert preview =~ "Good morning"
    assert preview =~ "Prices?"

    view |> element("[data-testid=interface-publish]") |> render_click()
    assert view |> element("[data-role=share]") |> render() =~ "/c/#{chat.token}"

    assert %{greeting: "Good morning", suggestions: ["Prices?"]} =
             Interfaces.get(ctx.project.id, "chat", chat.id)
  end

  test "explains a flow that asks for more than the message", ctx do
    fields = [Builder.field("email", "string", true)]
    chat = new_chat(ctx, %{payload_schema: fields, published: false})
    {:ok, view, _html} = live(ctx.conn, ctx.path <> "/#{chat.id}")
    assert view |> element("[data-role=chat-problem]") |> render() =~ "is required"
    view |> element("[data-testid=interface-publish]") |> render_click()
    assert view |> element("[data-role=publish-error]") |> render() =~ "email"
    refute Interfaces.open?(Interfaces.get(ctx.project.id, "chat", chat.id))
  end

  describe "the conversations" do
    test "appear with their messages and the way to each step", ctx do
      chat = new_chat(ctx)
      path = ctx.path <> "/#{chat.id}/conversations"
      {:ok, view, html} = live(ctx.conn, path)
      assert html =~ "No conversations yet"
      assert html =~ "/c/#{chat.token}"

      first = talk(chat, nil, "First one")
      send(view.pid, :refresh)
      assert view |> element("[data-role=open-conversation]") |> render() =~ "You said: First one"

      # A new one does not take the place of what the person reads
      talk(chat, nil, "Second one")
      send(view.pid, :refresh)
      open = view |> element("[data-role=open-conversation]") |> render()
      assert open =~ "First one"
      [%{id: execution_id}] = Interfaces.turns(chat, first)
      assert open =~ "?execution=#{execution_id}"

      view |> element("[data-role=conversation]", "Second one") |> render_click()
      assert view |> element("[data-role=open-conversation]") |> render() =~ "You said: Second"
    end

    test "have pages, and ignore a wrong address", ctx do
      chat = new_chat(ctx)

      for n <- 1..31,
          do:
            {:ok, _} =
              Interfaces.send_message(chat, nil, %{text: "Number #{n}", uploads: []}, nil)

      {:ok, view, _html} = live(ctx.conn, ctx.path <> "/#{chat.id}/conversations?conversation=x")
      assert render(view) =~ "Page 1 of 2"
      view |> element("a", "Next") |> render_click()
      assert view |> element("[data-role=conversation]") |> render() =~ "Number 1"
      assert view |> element("[data-role=open-conversation]") |> render() =~ "Number 1"
    end
  end

  test "the editor of a flow makes its chat", ctx do
    flow = active_flow_fixture(ctx.place)
    {:ok, view, _html} = live(ctx.conn, ctx.base <> "/flows/#{flow.id}/edit")
    view |> element("button[phx-click=open_automation_drawer]") |> render_click()

    {:ok, _view, html} =
      view
      |> element("[data-testid=flow-add-chat]")
      |> render_click()
      |> follow_redirect(ctx.conn)

    assert html =~ flow.name

    {:ok, view, _html} = live(ctx.conn, ctx.base <> "/flows/#{flow.id}/edit")
    view |> element("button[phx-click=open_automation_drawer]") |> render_click()
    assert view |> element("[data-role=flow-chat]") |> render() =~ "Not published"
    assert_has(view, "[data-testid=flow-add-form]")
  end

  test "people can send files only when the chat accepts them", ctx do
    chat = new_chat(ctx)
    {:ok, view, _html} = live(ctx.conn, ctx.path <> "/#{chat.id}")
    refute_has(view, "[data-role=interface-preview] input[type=file]")

    view |> element("#interface-editor") |> render_change(%{form: %{accept_files: "true"}})
    assert_has(view, "[data-role=interface-preview] input[type=file]")
    view |> element("#interface-editor") |> render_submit(%{form: %{accept_files: "true"}})
    assert Interfaces.get(ctx.project.id, "chat", chat.id).accept_files
  end
end
