defmodule BlackboexWeb.Components.Editor.PlanReviewCardTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :unit

  import Phoenix.LiveViewTest

  alias BlackboexWeb.Components.Editor.AgentChat
  alias BlackboexWeb.Components.Editor.PlanReviewCard

  describe "plan_review_card/1" do
    @plan %{
      id: "1",
      title: "Add input validation",
      markdown: "1. **Validate body**\n   - rejects blanks",
      editing: false
    }

    test "shows the plan as text, in an area that scrolls, and the buttons outside of it" do
      html = card(@plan)

      assert html =~ "Add input validation"
      assert html =~ "<strong>Validate body</strong>"
      assert html =~ "rejects blanks"
      refute html =~ "<textarea"

      area = html |> LazyHTML.from_fragment() |> LazyHTML.query(~s([data-role="plan-text"]))
      assert area |> LazyHTML.attribute("class") |> hd() =~ "min-h-0 overflow-y-auto"
      assert area |> LazyHTML.query("button") |> Enum.empty?()

      for event <- ~w(edit_plan approve_plan discard_plan),
          do: assert(html =~ ~s(phx-click="#{event}"))
    end

    test "shows a field with the text while the person changes it" do
      html = card(%{@plan | editing: true})

      assert html =~ ~s(phx-change="change_plan")
      assert html =~ "1. **Validate body**"
      assert html =~ "See it"
      assert html =~ ~s(phx-click="approve_plan")
    end

    defp card(plan),
      do: rendered_to_string(PlanReviewCard.plan_review_card(%{plan: plan, disabled: false}))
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
      plan = %{id: "1", title: "Draft plan", markdown: "1. step one", editing: false}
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
        configure_url: "/integrations"
      },
      overrides
    )
  end
end
