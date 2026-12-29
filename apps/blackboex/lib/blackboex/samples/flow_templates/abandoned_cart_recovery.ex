defmodule Blackboex.Samples.FlowTemplates.AbandonedCartRecovery do
  @moduledoc """
  Abandoned Cart Recovery template.

  E-commerce pipeline: calculates a discount based on cart total, schedules
  reminder/final-offer messages via delay steps, and short-circuits if the
  customer has already purchased.

  ## Flow graph

      Start → Calculate Discount → Wait Before Reminder → Send Reminder → Already Purchased?
        → 0: Apply Discount → Wait Before Final → Send Final Offer → End (Recovery Sent)
        → 1: No Action Needed → End (No Action)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the Abandoned Cart Recovery flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "abandoned_cart_recovery",
      name: "Abandoned Cart Recovery",
      description: "Sends reminders and discount offers to recover abandoned shopping carts",
      category: "E-commerce",
      icon: "hero-shopping-cart",
      definition: definition()
    }
  end

  @doc false
  @spec definition() :: map()
  def definition,
    do:
      definition(
        nodes(),
        edges([
          {"n1", "n2"},
          {"n2", "n3"},
          {"n3", "n4"},
          {"n4", "n5"},
          {"n5", "n6"},
          {"n6", "n7"},
          {"n7", "n8"},
          {"n8", "n9"},
          {"n5", 1, "n10"},
          {"n10", "n11"}
        ])
      )

  defp nodes do
    [
      node("n1", "start", {50, 250}, %{
        "name" => "Start",
        "execution_mode" => "sync",
        "timeout" => 30_000,
        "payload_schema" => [
          field("customer_name", "string", true, %{"min_length" => 1}),
          field("customer_email", "string", true, %{"min_length" => 1}),
          field("cart_total", "integer", true),
          field("cart_items", "array", false, %{"item_type" => "string"}),
          field("already_purchased", "boolean", false)
        ],
        "state_schema" => [
          variable("discount_percent", "integer", 0),
          variable("reminder_sent", "boolean", false),
          variable("final_offer_sent", "boolean", false),
          variable("recovered", "boolean", false),
          variable("step", "string", "start")
        ]
      }),
      node("n2", "elixir_code", {260, 250}, %{
        "name" => "Calculate Discount",
        "code" => ~S"""
        total = input["cart_total"] || 0

        discount =
          cond do
            total >= 10_000 -> 15
            total >= 5_000 -> 10
            true -> 5
          end

        new_state = state
          |> Map.put("discount_percent", discount)
          |> Map.put("step", "calculated")
        {input, new_state}
        """
      }),
      node("n3", "delay", {470, 250}, %{
        "name" => "Wait Before Reminder",
        "duration_ms" => 10,
        "max_duration_ms" => 1_000
      }),
      node("n4", "elixir_code", {680, 250}, %{
        "name" => "Send Reminder",
        "code" => ~S"""
        new_state = state
          |> Map.put("reminder_sent", true)
          |> Map.put("step", "reminded")
        {input, new_state}
        """
      }),
      node("n5", "condition", {890, 250}, %{
        "name" => "Already Purchased?",
        "expression" => ~S|if input["already_purchased"] == true, do: 1, else: 0|,
        "branch_labels" => %{
          "0" => "Still Abandoned",
          "1" => "Purchased"
        }
      }),
      node("n6", "elixir_code", {1100, 120}, %{
        "name" => "Apply Discount",
        "code" => ~S"""
        new_state = Map.put(state, "step", "discount_applied")
        {input, new_state}
        """
      }),
      node("n7", "delay", {1310, 120}, %{
        "name" => "Wait Before Final",
        "duration_ms" => 10,
        "max_duration_ms" => 1_000
      }),
      node("n8", "elixir_code", {1520, 120}, %{
        "name" => "Send Final Offer",
        "code" => ~S"""
        new_state = state
          |> Map.put("final_offer_sent", true)
          |> Map.put("step", "final_offer")
        {input, new_state}
        """
      }),
      node("n9", "end", {1730, 120}, %{
        "name" => "End (Recovery Sent)",
        "response_schema" => [
          field("discount_percent", "integer", true),
          field("reminder_sent", "boolean", true),
          field("final_offer_sent", "boolean", true),
          field("step", "string", true)
        ],
        "response_mapping" => [
          mapping("discount_percent"),
          mapping("reminder_sent"),
          mapping("final_offer_sent"),
          mapping("step")
        ]
      }),
      node("n10", "elixir_code", {1100, 400}, %{
        "name" => "No Action Needed",
        "code" => ~S"""
        new_state = state
          |> Map.put("recovered", true)
          |> Map.put("step", "already_purchased")
        {input, new_state}
        """
      }),
      node("n11", "end", {1310, 400}, %{
        "name" => "End (No Action)",
        "response_schema" => [
          field("discount_percent", "integer", true),
          field("reminder_sent", "boolean", true),
          field("recovered", "boolean", true),
          field("step", "string", true)
        ],
        "response_mapping" => [
          mapping("discount_percent"),
          mapping("reminder_sent"),
          mapping("recovered"),
          mapping("step")
        ]
      })
    ]
  end
end
