defmodule BlackboexWeb.ProjectSettingsLiveTest do
  @moduledoc "The general settings of a project: its name, and for how long it keeps its history."
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  alias Blackboex.Projects
  alias Blackboex.Repo

  setup [:register_and_log_in_user, :create_org]

  setup %{user: user, org: org} do
    project = project_fixture(%{user: user, org: org, name: "Billing"})
    %{project: project, path: "/orgs/#{org.slug}/projects/#{project.slug}/settings/general"}
  end

  defp old_execution(ctx, days) do
    flow_execution_fixture(%{flow: flow_fixture(Map.take(ctx, [:user, :org, :project]))})
    |> Ecto.Changeset.change(
      status: "completed",
      inserted_at: DateTime.add(DateTime.utc_now(), -days, :day)
    )
    |> Repo.update!()
  end

  defp choose(view, days),
    do: view |> element("[role=radio][value='#{days}']") |> render_click()

  defp history_days(ctx), do: Projects.get_project(ctx.org.id, ctx.project.id).history_days

  test "changes the name and the description", ctx do
    {:ok, view, _html} = live(ctx.conn, ctx.path)

    view
    |> form("#project-settings-form", project: %{name: "Payments", description: "Of clients"})
    |> render_submit()

    assert %{name: "Payments", description: "Of clients", history_days: 90} =
             Projects.get_project(ctx.org.id, ctx.project.id)
  end

  test "chooses for how long to keep the history, and says what goes before it is saved", ctx do
    old_execution(ctx, 40)
    old_execution(ctx, 5)
    {:ok, view, _html} = live(ctx.conn, ctx.path)

    assert_has(view, "[role=radio][value='90'][aria-checked=true]")
    assert_has(view, "[data-role=history-usage]", "2")
    refute_has(view, "[data-role=history-warning]")

    choose(view, 30)
    assert_has(view, "[role=radio][value='30'][aria-checked=true]")
    assert_has(view, "[data-role=history-warning]", "1 item is older")
    assert history_days(ctx) == 90

    view |> form("#project-settings-form") |> render_submit()
    assert history_days(ctx) == 30
  end

  test "keeps everything, and a change of the name does not lose the choice", ctx do
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    choose(view, "")
    view |> form("#project-settings-form", project: %{name: "Billing 2"}) |> render_change()
    assert_has(view, "[role=radio][value=''][aria-checked=true]")

    view |> form("#project-settings-form") |> render_submit()
    assert history_days(ctx) == nil
  end

  test "a person who only sees the project cannot save", ctx do
    viewer = user_fixture()
    org_member_fixture(%{org: ctx.org, user: viewer, role: :member})
    project_membership_fixture(%{project: ctx.project, user: viewer, role: :viewer})
    {:ok, view, _html} = ctx.conn |> log_in_user(viewer) |> live(ctx.path)

    choose(view, 30)
    view |> form("#project-settings-form") |> render_submit()
    assert history_days(ctx) == 90
  end
end
