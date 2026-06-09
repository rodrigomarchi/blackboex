defmodule BlackboexWeb.Components.Editor.PlanReviewCardTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :unit

  import Phoenix.LiveViewTest

  alias BlackboexWeb.Components.Editor.AgentChat
  alias BlackboexWeb.Components.Editor.PlanReviewCard

  describe "plan_review_card/1" do
    test "renders title, numbered steps, criteria, and approve/discard for a draft" do
      html =
        rendered_to_string(
          PlanReviewCard.plan_review_card(%{
            title: "Add input validation",
            status: "draft",
            steps: [
              %{title: "Validate body", acceptance_criteria: ["rejects blanks", "trims"]},
              %{title: "Return 422"}
            ],
            approve_event: "approve_plan",
            discard_event: "discard_plan",
            disabled: false
          })
        )

      assert html =~ ~s(data-role="plan-review-card")
      assert html =~ "Add input validation"
      assert html =~ "Validate body"
      assert html =~ "rejects blanks"
      assert html =~ "Return 422"
      assert html =~ ~s(phx-click="approve_plan")
      assert html =~ ~s(phx-click="discard_plan")
      assert html =~ "Approve"
    end

    test "hides the action buttons when the plan is not a draft" do
      html =
        rendered_to_string(
          PlanReviewCard.plan_review_card(%{
            title: "Already approved",
            status: "approved",
            steps: [%{title: "step"}]
          })
        )

      refute html =~ ~s(phx-click="approve_plan")
      assert html =~ "APPROVED"
    end
  end

  describe "plan_first_toggle/1" do
    test "reflects the active state and emits toggle_plan_first" do
      off =
        rendered_to_string(PlanReviewCard.plan_first_toggle(%{active: false, disabled: false}))

      assert off =~ ~s(phx-click="toggle_plan_first")
      assert off =~ "Plan first: off"
      assert off =~ ~s(aria-pressed="false")

      on = rendered_to_string(PlanReviewCard.plan_first_toggle(%{active: true, disabled: false}))
      assert on =~ "Plan first: on"
      assert on =~ ~s(aria-pressed="true")
    end
  end

  describe "agent_chat composition" do
    test "shows the plan-first toggle when no plan is pending" do
      html = rendered_to_string(AgentChat.agent_chat(assigns(%{variant: :playground})))

      assert html =~ ~s(data-role="plan-first-toggle")
      refute html =~ ~s(data-role="plan-review-card")
    end

    test "shows the review card (and hides the toggle) when a plan is pending" do
      plan = %{title: "Draft plan", status: "draft", steps: [%{title: "step one"}]}
      html = rendered_to_string(AgentChat.agent_chat(assigns(%{variant: :page, plan: plan})))

      assert html =~ ~s(data-role="plan-review-card")
      assert html =~ "Draft plan"
      refute html =~ ~s(data-role="plan-first-toggle")
    end
  end

  defp assigns(overrides) do
    Map.merge(
      %{
        messages: [],
        input: "",
        loading: false,
        current_stream: nil,
        current_stream_mode: nil,
        cancelable: false,
        plan: nil,
        plan_first: false,
        llm_configured?: true,
        configure_url: "/settings/llm"
      },
      overrides
    )
  end
end
