defmodule BlackboexWeb.ScheduleLiveTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  alias Blackboex.Flows
  alias Blackboex.FlowSchedules

  setup [:register_and_log_in_user, :create_org, :create_active_flow]

  setup %{org: org, project: project} do
    %{path: "/orgs/#{org.slug}/projects/#{project.slug}/schedules"}
  end

  defp open(conn, path),
    do: conn |> put_connect_params(%{"timezone" => "Asia/Tokyo"}) |> live(path)

  defp row(view), do: view |> element("[data-role=schedule-row]") |> render()

  defp choose(view, field, value),
    do: view |> element("button[phx-value-field=#{field}][value='#{value}']") |> render_click()

  defp words(view), do: view |> element("[data-role=cadence-words]") |> render()

  defp save(view), do: view |> element("[data-testid=schedule-save]") |> render_click()

  describe "the list" do
    test "without schedules, offers some to start from", ctx do
      {:ok, view, html} = open(ctx.conn, ctx.path)

      assert html =~ "Nothing runs by itself yet"
      refute_has(view, "[data-testid=schedule-new]")
      starter = URI.encode_query(cron: "0 9 * * 1")
      assert_has(view, "a[href='#{ctx.path}/new?#{starter}']")
    end

    test "shows a schedule in words, with its next run where the viewer is", ctx do
      flow_schedule_fixture(%{flow: ctx.flow, cron: "30 2 * * *", timezone: "UTC"})
      {:ok, view, _html} = open(ctx.conn, ctx.path)

      assert row(view) =~ "Nightly report"
      assert row(view) =~ "Every day at 02:30"
      # 02:30 UTC is 11:30 in Tokyo
      assert row(view) =~ ", 11:30"
      assert view |> element("[data-role=next-run]") |> render() =~ "Nightly report"
      assert render(view) =~ ~r/<span[^>]*>\s*1 run\s*<\/span>/
      assert_has(view, "[data-role=timeline-mark]")
    end

    test "draws many runs in a day as a band, and counts them", ctx do
      flow_schedule_fixture(%{flow: ctx.flow, cron: "*/10 * * * *"})
      {:ok, view, _html} = open(ctx.conn, ctx.path)

      assert_has(view, ".timeline-band")
      refute_has(view, "[data-role=timeline-mark]")
      assert render(view) =~ "144 runs"
    end

    test "runs now, and shows the run", ctx do
      schedule = flow_schedule_fixture(%{flow: ctx.flow})
      {:ok, view, _html} = open(ctx.conn, ctx.path)

      assert view |> element("button[phx-click=run_now]") |> render_click() =~
               "Nightly report started."

      assert %{^schedule => [run]} =
               [schedule]
               |> FlowSchedules.recent_runs(5)
               |> Map.new(fn {_id, r} -> {schedule, r} end)

      assert_has(view, "[data-role=status-strip] a[href$='edit?execution=#{run.id}']")
    end

    test "pauses and resumes", ctx do
      schedule = flow_schedule_fixture(%{flow: ctx.flow})
      {:ok, view, _html} = open(ctx.conn, ctx.path)

      view |> element("[role=switch]") |> render_click()
      assert row(view) =~ "Paused"
      refute_has(view, "[data-role=next-run]")
      refute FlowSchedules.get(ctx.project.id, schedule.id).enabled

      view |> element("[role=switch]") |> render_click()
      assert FlowSchedules.get(ctx.project.id, schedule.id).next_run_at
    end

    test "deletes after a confirmation", ctx do
      schedule = flow_schedule_fixture(%{flow: ctx.flow})
      {:ok, view, _html} = open(ctx.conn, ctx.path)

      assert view |> element("button[phx-value-action=delete]") |> render_click() =~
               "Delete schedule?"

      render_click(view, "delete", %{"id" => schedule.id})
      refute FlowSchedules.get(ctx.project.id, schedule.id)
      assert render(view) =~ "Nothing runs by itself yet"
    end

    test "says when the flow is not active and what runs if it fails", ctx do
      flow_schedule_fixture(%{flow: ctx.flow})
      other = flow_fixture(%{user: ctx.user, org: ctx.org, name: "Warn the team"})
      {:ok, flow} = Flows.set_error_flow(ctx.flow, other.id)
      {:ok, _flow} = Flows.deactivate_flow(flow)
      {:ok, view, _html} = open(ctx.conn, ctx.path)

      assert row(view) =~ "Activate it to run"
      assert row(view) =~ "If it fails, runs Warn the team"
      assert row(view) =~ "Waiting"
    end

    test "neither shows nor changes schedules of another project", ctx do
      other = flow_schedule_fixture()
      {:ok, view, html} = open(ctx.conn, ctx.path)

      assert html =~ "Nothing runs by itself yet"
      assert render_click(view, "delete", %{"id" => other.id}) =~ "Could not change the schedule."
      assert FlowSchedules.get(other.flow.project_id, other.id)
    end

    test "who can only see the project changes nothing", ctx do
      schedule = flow_schedule_fixture(%{flow: ctx.flow})
      viewer = user_fixture()
      org_member_fixture(%{org: ctx.org, user: viewer, role: :member})
      project_membership_fixture(%{project: ctx.project, user: viewer, role: :viewer})
      {:ok, view, _html} = ctx.conn |> log_in_user(viewer) |> open(ctx.path)

      for event <- ~w(toggle run_now delete),
          do: assert(render_click(view, event, %{"id" => schedule.id}) =~ "Not authorized.")

      assert FlowSchedules.get(ctx.project.id, schedule.id).enabled
    end
  end

  describe "the form" do
    test "picks a flow by its name", ctx do
      flow_fixture(%{user: ctx.user, org: ctx.org, name: "Another one"})
      {:ok, view, _html} = open(ctx.conn, ctx.path <> "/new")

      assert_has(view, "[data-testid=schedule-save][disabled]")
      html = view |> element("#schedule-flow-search") |> render_change(%{"search" => "nightly"})
      refute html =~ "Another one"
      view |> element("#schedule-flow button[phx-value-id='#{ctx.flow.id}']") |> render_click()
      save(view)

      assert [%{cron: "0 9 * * 1-5", timezone: "Asia/Tokyo"}] =
               FlowSchedules.list_for_flow(ctx.flow.id)
    end

    test "saves what was chosen", ctx do
      {:ok, view, _html} = open(ctx.conn, ctx.path <> "/new?flow=#{ctx.flow.id}")

      choose(view, "kind", "weekly")
      choose(view, "all_weekdays", "0,6")
      choose(view, "weekdays", 0)
      choose(view, "hours", 18)
      choose(view, "minute", 30)
      assert words(view) =~ "Every Saturday at 09:30 and 18:30"
      assert view |> element("[data-role=upcoming-list]") |> render() =~ "18:30"

      save(view)
      assert_redirect(view, ctx.path)

      assert [%{cron: "30 9,18 * * 6", timezone: "Asia/Tokyo", enabled: true}] =
               FlowSchedules.list_for_flow(ctx.flow.id)
    end

    test "the last time cannot be turned off", ctx do
      {:ok, view, _html} = live(ctx.conn, ctx.path <> "/new?cron=0+9+*+*+*")
      choose(view, "hours", 9)
      assert words(view) =~ "Every day at 09:00"
    end

    test "each way to repeat has its own choices", ctx do
      {:ok, view, _html} = live(ctx.conn, ctx.path <> "/new")

      choose(view, "kind", "minutes")
      choose(view, "interval", 5)
      assert words(view) =~ "Every 5 minutes"

      choose(view, "kind", "hourly")
      choose(view, "minute", 15)
      assert words(view) =~ "Every hour at :15"

      choose(view, "kind", "monthly")
      assert choose(view, "days", 31) =~ "Months without that day are skipped."
    end

    test "checks a cron expression", ctx do
      {:ok, view, _html} = live(ctx.conn, ctx.path <> "/new?flow=#{ctx.flow.id}")
      choose(view, "kind", "custom")
      form = element(view, "#cadence-cron-form")

      assert render_change(form, %{"cron" => "bad"}) =~ "This is not a cron expression."
      assert_has(view, "[data-testid=schedule-save][disabled]")

      render_change(form, %{"cron" => "0 9 * 6 *"})
      refute_has(view, "[data-testid=schedule-save][disabled]")
    end

    test "checks the time zone", ctx do
      {:ok, view, _html} = live(ctx.conn, ctx.path <> "/new?flow=#{ctx.flow.id}")
      form = element(view, "#schedule-timezone-form")

      assert render_change(form, %{"timezone" => "Mars"}) =~ "Choose a time zone of the list."
      assert_has(view, "[data-testid=schedule-save][disabled]")
      refute render_change(form, %{"timezone" => "Europe/Lisbon"}) =~ "Choose a time zone"
    end

    test "asks for the input of the flow and checks it", ctx do
      flow =
        set_definition!(
          ctx.flow,
          linear_definition([],
            start: %{
              "payload_schema" => [%{"name" => "email", "type" => "string", "required" => true}]
            }
          )
        )

      {:ok, view, html} = live(ctx.conn, ctx.path <> "/new?flow=#{flow.id}")
      assert html =~ "schedule-input-#{flow.id}"

      render_hook(view, "input", %{"value" => "[]"})
      assert save(view) =~ "Must be a JSON object"

      render_hook(view, "input", %{"value" => "{}"})
      save(view)
      assert FlowSchedules.list_for_flow(flow.id) == []

      render_hook(view, "input", %{"value" => ~s({"email": "ana@example.com"})})
      save(view)
      assert [%{input: %{"email" => "ana@example.com"}}] = FlowSchedules.list_for_flow(flow.id)
    end

    test "edits a schedule, but not its flow", ctx do
      schedule = flow_schedule_fixture(%{flow: ctx.flow, cron: "0 9 * * *"})
      {:ok, view, _html} = live(ctx.conn, "#{ctx.path}/#{schedule.id}/edit")

      refute_has(view, "[phx-click=change_flow]")
      choose(view, "minute", 45)
      save(view)
      assert FlowSchedules.get(ctx.project.id, schedule.id).cron == "45 9 * * *"
    end

    test "does not open a schedule of another project", ctx do
      other = flow_schedule_fixture()
      path = ctx.path
      assert {:error, {:live_redirect, %{to: ^path}}} = live(ctx.conn, "#{path}/#{other.id}/edit")
    end
  end
end
