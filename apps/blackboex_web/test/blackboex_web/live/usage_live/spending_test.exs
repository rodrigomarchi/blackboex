defmodule BlackboexWeb.UsageLive.SpendingTest do
  use BlackboexWeb.ConnCase, async: true

  alias Blackboex.Flows
  alias Blackboex.Projects

  @moduletag :liveview

  setup [:register_and_log_in_user, :create_org, :create_project, :create_flow]

  setup %{org: org, project: project, flow: flow} do
    {:ok, flow} = Flows.move_flow(flow, project.id)
    org_path = "/orgs/#{org.slug}"
    project_path = "#{org_path}/projects/#{project.slug}"
    %{flow: flow, org_path: org_path, project_path: project_path}
  end

  defp spend(ctx, micros, attrs \\ %{}) do
    %{organization_id: ctx.org.id, project_id: ctx.project.id, cost_micros: micros}
    |> Map.merge(attrs)
    |> llm_usage_fixture()
  end

  defp open(ctx, path \\ nil) do
    {:ok, view, _html} = live(ctx.conn, path || "#{ctx.project_path}/usage/spending")
    view
  end

  defp limit!(ctx, dollars) do
    {:ok, _project} = Projects.update_project(ctx.project, %{ai_limit_micros: dollars})
  end

  defp member(ctx) do
    member =
      %{org: ctx.org, role: :member} |> org_member_fixture() |> Blackboex.Repo.preload(:user)

    project_membership_fixture(%{project: ctx.project, user: member.user, role: :viewer})
    log_in_user(ctx.conn, member.user)
  end

  describe "the spending of a project" do
    test "shows the total, and where the money went", ctx do
      spend(ctx, 1_500_000, %{flow_id: ctx.flow.id, model: "claude-haiku"})
      spend(ctx, 250_000, %{operation: "page_agent", model: "claude-haiku"})
      view = open(ctx)

      assert_has(view, "[data-role=spending-total]", "$1.75")
      assert_has(view, "#spending-flows", ctx.flow.name)
      assert_has(view, "#spending-flows", "$1.50")
      assert_has(view, "#spending-operations", "AI of the pages")
      assert_has(view, "#spending-models", "claude-haiku")
      refute_has(view, "#spending-projects")
      refute_has(view, "[data-role=unpriced]")
    end

    test "says when nobody knows the price of a model", ctx do
      spend(ctx, 0, %{model: "local-model"})
      view = open(ctx)
      assert_has(view, "[data-role=unpriced]", "1 call has")
      refute_has(view, "[data-role=cut]")
    end

    test "a call that was cut is not a model without a price", ctx do
      spend(ctx, 0, %{input_tokens: 0, output_tokens: 0, error: "interrupted"})
      view = open(ctx)
      assert_has(view, "[data-role=cut]", "1 call ended")
      refute_has(view, "[data-role=unpriced]")
    end

    test "goes to other months, and never to the future", ctx do
      last_month = Date.shift(Date.utc_today(), month: -1)
      spend(ctx, 3_000_000, %{inserted_at: DateTime.new!(last_month, ~T[12:00:00.000000])})
      view = open(ctx)

      assert_has(view, "[data-role=spending-total]", "$0.00")
      refute_has(view, "a[aria-label='Next month']")

      view |> element("a[aria-label='Previous month']") |> render_click()
      assert_has(view, "[data-role=spending-total]", "$3.00")
      assert_has(view, "a[aria-label='Next month']")

      this_month = Calendar.strftime(Date.utc_today(), "%B %Y")

      for wrong <- ["month=2999-01", "month=x", "month[]=1"] do
        view = open(ctx, "#{ctx.project_path}/usage/spending?#{wrong}")
        assert_has(view, "[data-role=month]", this_month)
      end
    end

    test "does not have the numbers of another project", ctx do
      other = project_fixture(%{user: ctx.user, org: ctx.org, name: "Other"})
      spend(ctx, 9_000_000, %{project_id: other.id})
      assert_has(open(ctx), "[data-role=spending-total]", "$0.00")
    end
  end

  describe "limits" do
    test "the project gets one, changes it and removes it", ctx do
      spend(ctx, 2_500_000)
      view = open(ctx)
      refute_has(view, "[data-role=spending-limit]")

      view |> element("[data-role=project-limit]") |> render_click()
      view |> form("#limit-form", %{limit: "much"}) |> render_submit()
      assert_has(view, "#limit-form", "must be an amount in dollars")

      view |> form("#limit-form", %{limit: "10"}) |> render_submit()
      assert_has(view, "[data-role=spending-limit][data-level=ok]", "25%")
      assert_has(view, "[data-role=spending-limit]", "$7.50 left")

      view |> element("[data-role=project-limit]") |> render_click()
      view |> element("button", "Remove the limit") |> render_click()
      refute_has(view, "[data-role=spending-limit]")
    end

    test "a flow has its own", ctx do
      Flows.set_ai_limit(ctx.flow, "1")
      view = open(ctx)
      view |> element("[data-role=flow-limit]", "$1.00") |> render_click()
      view |> form("#limit-form", %{limit: "4.50"}) |> render_submit()

      assert_has(view, "[data-role=flow-limit]", "$4.50")
      assert Flows.get_flow(ctx.org.id, ctx.flow.id).ai_limit_micros == 4_500_000
    end

    test "nobody reaches the flow of another project", ctx do
      stranger = flow_fixture()
      view = open(ctx)
      html = render_click(view, "edit_limit", %{"scope" => "flow", "id" => stranger.id})

      assert html =~ "Flow not found."
      refute_has(view, "#limit-form")
    end

    test "a member sees the numbers and cannot change them", ctx do
      view = open(%{ctx | conn: member(ctx)})
      assert_has(view, "[data-role=spending-total]")
      refute_has(view, "[data-role=project-limit]")
      refute_has(view, "[data-role=flow-limit]")

      # Without the button the event can still arrive
      render_click(view, "edit_limit", %{"scope" => "project"})
      assert render_click(view, "save_limit", %{"limit" => "10"}) =~ "Not authorized."
      assert Projects.get_project(ctx.org.id, ctx.project.id).ai_limit_micros == nil
    end
  end

  describe "the warning on the pages of the project" do
    test "comes when the limit is close, and again when AI stops", ctx do
      limit!(ctx, "10")
      spend(ctx, 7_000_000)
      refute_has(open(ctx, "#{ctx.project_path}/flows"), "[data-role=spending-banner]")

      spend(ctx, 1_500_000)
      near = open(ctx, "#{ctx.project_path}/flows")
      assert_has(near, "[data-role=spending-banner][data-level=near]", "85%")

      spend(ctx, 1_500_000)
      page = page_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project})

      for path <- ["/tables", "/pages/#{page.slug}/edit"] do
        view = open(ctx, ctx.project_path <> path)
        assert_has(view, "[data-role=spending-banner][data-level=reached]", "AI stopped")
      end

      # The page of the spending says it with its own numbers
      view = open(ctx)
      refute_has(view, "[data-role=spending-banner]")
      assert_has(view, "[data-role=spending-limit][data-level=reached]", "AI stopped")
    end

    test "the editor of a flow also has the one of the flow", ctx do
      Flows.set_ai_limit(ctx.flow, "1")
      spend(ctx, 1_000_000, %{flow_id: ctx.flow.id})

      refute_has(open(ctx, "#{ctx.project_path}/flows"), "[data-role=spending-banner]")
      editor = open(ctx, "#{ctx.project_path}/flows/#{ctx.flow.id}/edit")
      assert_has(editor, "[data-role=spending-banner]", "AI stopped in this flow")
    end
  end

  describe "the spending of an organization" do
    test "adds up the projects that the person can enter", ctx do
      limit!(ctx, "4")
      spend(ctx, 2_000_000)
      other = project_fixture(%{user: ctx.user, org: ctx.org, name: "Secret"})
      spend(ctx, 5_000_000, %{project_id: other.id})

      view = open(ctx, "#{ctx.org_path}/usage/spending")
      assert_has(view, "[data-role=spending-total]", "$7.00")
      assert_has(view, "#spending-projects", "50% of its limit")
      refute_has(view, "[data-role=project-limit]")

      view = open(%{ctx | conn: member(ctx)}, "#{ctx.org_path}/usage/spending")
      assert_has(view, "[data-role=spending-total]", "$2.00")
      refute_has(view, "#spending-projects", "Secret")
    end
  end
end
