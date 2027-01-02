defmodule BlackboexWeb.FlowLive.HistoryTest do
  @moduledoc "The history in the editor: filter by status, pages, and the way back from a run."
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  alias Blackboex.Projects
  alias Blackboex.Repo

  setup [:register_and_log_in_user, :create_org, :create_flow]

  setup %{org: org, project: project, flow: flow} do
    base = "/orgs/#{org.slug}/projects/#{project.slug}"
    %{base: base, path: "#{base}/flows/#{flow.id}/edit"}
  end

  defp runs(flow, status, count) do
    for n <- 1..count do
      flow_execution_fixture(%{flow: flow})
      |> Ecto.Changeset.change(
        status: status,
        inserted_at: DateTime.add(DateTime.utc_now(), -n, :minute)
      )
      |> Repo.update!()
    end
  end

  defp rows(view), do: view |> render() |> LazyHTML.from_fragment() |> rows_of()

  defp rows_of(html),
    do: html |> LazyHTML.query("[data-testid=flow-execution-row]") |> Enum.count()

  test "opens at the last runs, and filters by status", ctx do
    runs(ctx.flow, "completed", 3)
    [failed] = runs(ctx.flow, "failed", 1)
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    refute_has(view, "[data-testid=flow-executions-drawer]")

    view |> element("[phx-click=open_executions_drawer]") |> render_click()
    assert_patch(view, "#{ctx.path}?history=all")
    assert rows(view) == 4

    view |> element("[data-filter=failed]") |> render_click()
    assert_patch(view, "#{ctx.path}?history=failed")
    assert_has(view, "[data-filter=failed][aria-current=true]", "1")
    assert_has(view, "[data-execution-id='#{failed.id}']")
    assert rows(view) == 1

    assert view |> element("[data-filter=waiting]") |> render_click() =~ "Nothing waits"
  end

  test "shows a text as it is, and data as JSON", ctx do
    show = fn output ->
      [execution] = runs(ctx.flow, "completed", 1)
      execution |> Ecto.Changeset.change(output: output) |> Repo.update!()
      {:ok, view, _html} = live(ctx.conn, "#{ctx.path}?execution=#{execution.id}")
      {view, "#exec-drawer-output-#{execution.id}"}
    end

    {view, editor} = show.("Only a text")
    assert_has(view, "#{editor}[data-language=text][data-value='Only a text']")

    {view, editor} = show.(%{"total" => 1})
    assert_has(view, "#{editor}[data-language=json]")
  end

  test "says which event a run waits for, until when, and where to send it", ctx do
    flow =
      set_definition!(
        ctx.flow,
        linear_definition([{"webhook_wait", %{"event_type" => "paid", "timeout_ms" => 60_000}}])
      )

    {:ok, %{execution_id: id}} = Blackboex.FlowExecutor.execute_sync(flow, %{})
    {:ok, view, _html} = live(ctx.conn, "#{ctx.path}?execution=#{id}")
    url = Blackboex.FlowExecutions.resume_url(flow, id, "paid")
    assert_has(view, "[data-role=execution-event] code", url)
    assert_has(view, "[data-role=execution-event]", "Until")

    # The automation is about the flow, and not about this run
    view |> element("button[phx-click=open_automation_drawer]") |> render_click()
    assert_patch(view, ctx.path)
    refute_has(view, "[data-testid=flow-executions-drawer]")
    assert render(view) =~ "webhooks/flows"
  end

  test "loads by page, and goes back from a run to the same place", ctx do
    runs(ctx.flow, "completed", 30)
    {:ok, view, _html} = live(ctx.conn, "#{ctx.path}?history=completed")
    assert rows(view) == 25

    view |> element("a", "Next") |> render_click()
    assert_patch(view, "#{ctx.path}?history=completed&page=2")
    assert rows(view) == 5

    view
    |> element("[data-testid=flow-execution-row]:first-child")
    |> render_click()

    assert_has(view, "[data-testid=flow-execution-status]", "Completed")

    view |> element("[phx-click=deselect_execution]") |> render_click()
    assert_patch(view, "#{ctx.path}?history=completed&page=2")
    assert rows(view) == 5

    view |> element("[phx-click=close_executions_drawer]") |> render_click()
    assert_patch(view, ctx.path)
    refute_has(view, "[data-testid=flow-executions-drawer]")
  end

  test "an address that is wrong shows what there is", ctx do
    runs(ctx.flow, "completed", 1)
    {:ok, view, _html} = live(ctx.conn, "#{ctx.path}?history=nope&page=9")
    assert_has(view, "[data-filter=all][aria-current=true]")
    assert rows(view) == 1
  end

  test "says for how long the project keeps it", ctx do
    note = "[data-role=history-days][href='#{ctx.base}/settings']"
    {:ok, project} = Projects.update_project(ctx.project, %{history_days: 90})
    {:ok, view, _html} = live(ctx.conn, "#{ctx.path}?history=all")
    assert_has(view, note, "Kept for 90 days")

    {:ok, _project} = Projects.update_project(project, %{history_days: nil})
    {:ok, view, _html} = live(ctx.conn, "#{ctx.path}?history=all")
    assert_has(view, note, "keeps everything")
  end

  test "goes from a run to the run of the flow inside it, and back", ctx do
    inner =
      flow_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project, name: "Ship it"})

    set_definition!(
      inner,
      linear_definition([{"elixir_code", %{"code" => ~s|raise "no truck"|}}])
    )

    run =
      ended_execution_fixture(%{
        flow: ctx.flow,
        definition: linear_definition([{"sub_flow", %{"flow_id" => inner.id}}])
      })

    {:ok, view, _html} = live(ctx.conn, "#{ctx.path}?execution=#{run.id}")
    assert render(view) =~ "The flow “Ship it” failed: no truck"
    refute_has(view, "[data-role=execution-started-by]")

    view |> element("[data-testid=flow-execution-node-row][data-node-id=n2]") |> render_click()
    link = element(view, "[data-role=execution-started]")
    assert render(link) =~ "Ship it"

    {:ok, inside, _html} = link |> render_click() |> follow_redirect(ctx.conn)
    assert_has(inside, "[data-role=execution-started-by]", ctx.flow.name)
  end

  test "a long run says its minutes", ctx do
    [run] = runs(ctx.flow, "completed", 1)
    run |> Ecto.Changeset.change(duration_ms: 900_600) |> Repo.update!()
    {:ok, _view, html} = live(ctx.conn, "#{ctx.path}?execution=#{run.id}")
    assert html =~ "15m 0s"
  end
end
