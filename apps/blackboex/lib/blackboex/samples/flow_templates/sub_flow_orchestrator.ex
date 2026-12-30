defmodule Blackboex.Samples.FlowTemplates.SubFlowOrchestrator do
  @moduledoc """
  Sub-flow Orchestrator template: a flow that uses two others.

  The order goes to "Payment Validator" and then to "Inventory Checker", two flows that come with
  this one, and that any other flow can use. The output of a sub-flow is the input of the next
  step, so the order stays in the state.

  ## Flow graph

      Start → Keep the Order → Validate Payment (sub-flow) → Note Payment → Payment Valid?
        → 0: Check Inventory (sub-flow) → Note Inventory → Inventory Available?
            → 0: Confirm → End (Order Confirmed)
            → 1: Hold → End (Inventory Hold)
        → 1: Payment Validation Failed
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the Sub-flow Orchestrator flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "sub_flow_orchestrator",
      name: "Sub-flow Orchestrator",
      description: "An order that goes through two other flows: the payment and the inventory",
      category: "Getting Started",
      icon: "hero-squares-2x2",
      definition: definition(),
      needs: %{flows: [payment_validator(), inventory_checker()]}
    }
  end

  @doc false
  @spec definition() :: map()
  def definition do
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
        {"n9", "n10"},
        {"n8", 1, "n11"},
        {"n11", "n12"},
        {"n5", 1, "n13"}
      ])
    )
  end

  defp nodes do
    [
      node("n1", "start", {50, 250}, %{
        "name" => "Start",
        "execution_mode" => "sync",
        "timeout" => 30_000,
        "payload_schema" => [
          field("order_id", "string", true, %{"min_length" => 1}),
          field("customer_id", "string", true),
          field("items", "array", true, %{"item_type" => "object"}),
          field("total_amount", "integer", true)
        ],
        "state_schema" => [
          variable("order", "object", %{}),
          variable("payment_valid", "boolean", false),
          variable("inventory_available", "boolean", false),
          variable("order_status", "string", "pending"),
          variable("payment_result", "object", %{}),
          variable("inventory_result", "object", %{})
        ]
      }),
      node("n2", "elixir_code", {270, 250}, %{
        "name" => "Keep the Order",
        "code" => ~S|{input, Map.put(state, "order", input)}|
      }),
      node("n3", "sub_flow", {490, 250}, %{
        "name" => "Validate Payment",
        "flow_id" => "payment-validator",
        "input_mapping" => %{
          "customer_id" => ~S|state["order"]["customer_id"]|,
          "amount" => ~S|state["order"]["total_amount"]|
        },
        "timeout_ms" => 30_000
      }),
      node("n4", "elixir_code", {710, 250}, %{
        "name" => "Note Payment",
        "code" => ~S"""
        {input, Map.merge(state, %{"payment_valid" => input["valid"], "payment_result" => input})}
        """
      }),
      node("n5", "condition", {930, 250}, %{
        "name" => "Payment Valid?",
        "expression" => ~S|if state["payment_valid"], do: 0, else: 1|,
        "branch_labels" => %{"0" => "Valid", "1" => "Failed"}
      }),
      node("n6", "sub_flow", {1150, 150}, %{
        "name" => "Check Inventory",
        "flow_id" => "inventory-checker",
        "input_mapping" => %{"items" => ~S|state["order"]["items"]|},
        "timeout_ms" => 30_000
      }),
      node("n7", "elixir_code", {1370, 150}, %{
        "name" => "Note Inventory",
        "code" => ~S"""
        {input,
         Map.merge(state, %{
           "inventory_available" => input["available"],
           "inventory_result" => input
         })}
        """
      }),
      node("n8", "condition", {1590, 150}, %{
        "name" => "Inventory Available?",
        "expression" => ~S|if state["inventory_available"], do: 0, else: 1|,
        "branch_labels" => %{"0" => "Available", "1" => "Hold"}
      }),
      node("n9", "elixir_code", {1810, 60}, %{
        "name" => "Confirm",
        "code" => ~S|{input, Map.put(state, "order_status", "confirmed")}|
      }),
      node("n10", "end", {2030, 60}, %{
        "name" => "End (Order Confirmed)",
        "response_schema" => [
          field("order_status", "string", true),
          field("payment_valid", "boolean", true),
          field("inventory_available", "boolean", true),
          field("payment_result", "object", true),
          field("inventory_result", "object", true)
        ],
        "response_mapping" => [
          mapping("order_status"),
          mapping("payment_valid"),
          mapping("inventory_available"),
          mapping("payment_result"),
          mapping("inventory_result")
        ]
      }),
      node("n11", "elixir_code", {1810, 260}, %{
        "name" => "Hold",
        "code" => ~S|{input, Map.put(state, "order_status", "inventory_hold")}|
      }),
      node("n12", "end", {2030, 260}, %{
        "name" => "End (Inventory Hold)",
        "response_schema" => [
          field("order_status", "string", true),
          field("payment_valid", "boolean", true),
          field("inventory_available", "boolean", true)
        ],
        "response_mapping" => [
          mapping("order_status"),
          mapping("payment_valid"),
          mapping("inventory_available")
        ]
      }),
      node("n13", "fail", {1150, 380}, %{
        "name" => "Payment Validation Failed",
        "message" => ~S|"Payment validation failed for order #{state["order"]["order_id"]}"|
      })
    ]
  end

  # ── The two flows that it uses ───────────────────────────────

  defp payment_validator do
    %{
      slug: "payment-validator",
      name: "Payment Validator",
      description: "Says if a payment can go on. The Sub-flow Orchestrator uses it.",
      definition:
        child(
          [field("customer_id", "string", false), field("amount", "integer", true)],
          "Check the Payment",
          ~S"""
          valid = input["amount"] > 0 and input["customer_id"] not in [nil, ""]
          reason = if valid, do: "Payment authorized", else: "Invalid amount or customer"
          {input, Map.merge(state, %{"valid" => valid, "reason" => reason})}
          """,
          [variable("valid", "boolean", false), variable("reason", "string", "")]
        )
    }
  end

  defp inventory_checker do
    %{
      slug: "inventory-checker",
      name: "Inventory Checker",
      description: "Says if there are items to send. The Sub-flow Orchestrator uses it.",
      definition:
        child(
          [field("items", "array", true, %{"item_type" => "object"})],
          "Check the Items",
          ~S"""
          available = input["items"] != []
          {input, Map.merge(state, %{"available" => available, "warehouse" => "north"})}
          """,
          [variable("available", "boolean", false), variable("warehouse", "string", "")]
        )
    }
  end

  # Start, one step of code, and an end that answers with the whole state
  defp child(payload, name, code, state) do
    definition(
      [
        node("n1", "start", {50, 250}, %{
          "name" => "Start",
          "execution_mode" => "sync",
          "timeout" => 30_000,
          "payload_schema" => payload,
          "state_schema" => state
        }),
        node("n2", "elixir_code", {270, 250}, %{"name" => name, "code" => code}),
        node("n3", "end", {490, 250}, %{
          "name" => "End",
          "response_schema" => for(field <- state, do: field(field["name"], field["type"], true)),
          "response_mapping" => for(field <- state, do: mapping(field["name"]))
        })
      ],
      linear_edges(3)
    )
  end
end
