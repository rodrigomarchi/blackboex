defmodule Blackboex.Samples.FlowTemplates.SubFlowOrchestrator do
  @moduledoc """
  Sub-flow Orchestrator template — demonstrates flow composition patterns.

  A parent "Order Processing" flow invokes two separate child flows: one for
  payment validation and one for inventory check, then aggregates results.
  Shows how to build modular, composable flows.

  ## On sub_flow nodes

  The `sub_flow` node requires a live `flow_id` UUID at runtime (assigned when
  you deploy a child flow). Since templates cannot embed UUIDs, this template
  simulates sub-flow behavior with `elixir_code` nodes that replicate what the
  child flows would do.

  **To convert to real sub_flow nodes in production:**
  1. Create and deploy "Payment Validator" and "Inventory Checker" child flows
  2. Replace `n2` with:
     ```
     %{"type" => "sub_flow", "data" => %{"flow_id" => "<payment_validator_uuid>", ...}}
     ```
  3. Replace `n4` with:
     ```
     %{"type" => "sub_flow", "data" => %{"flow_id" => "<inventory_checker_uuid>", ...}}
     ```

  ## Flow graph

      Start (order_id, customer_id, items, total_amount)
        → Invoke: Validate Payment (simulated sub-flow)
        → Payment Valid? (condition: 2-way)
          → Port 0 (valid): Invoke: Check Inventory (simulated sub-flow)
              → Inventory Available? (condition: 2-way)
                → Port 0 (available): Aggregate Results → End (Order Confirmed)
                → Port 1 (hold):      Inventory Unavailable → End (Inventory Hold)
          → Port 1 (failed): Payment Failed (elixir_code) → Fail (Payment Validation)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the Sub-flow Orchestrator flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "sub_flow_orchestrator",
      name: "Sub-flow Orchestrator",
      description:
        "Demonstrates flow composition — parent flow coordinates payment and inventory child flows",
      category: "Getting Started",
      icon: "hero-squares-2x2",
      definition: definition()
    }
  end

  @doc false
  @spec definition() :: map()
  def definition, do: definition(nodes(), edges(connections()))

  defp nodes do
    [
      # ── n1: Start ──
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
          variable("payment_valid", "boolean", false),
          variable("inventory_available", "boolean", false),
          variable("order_status", "string", "pending"),
          variable("payment_result", "object", %{}),
          variable("inventory_result", "object", %{})
        ]
      }),

      # ── n2: Invoke: Validate Payment (Sub-flow simulation) ──
      # In production: replace with sub_flow node pointing to "payment_validator" flow.
      # The child flow would receive: customer_id, amount → returns: valid (bool), reason (str)
      node("n2", "elixir_code", {270, 250}, %{
        "name" => "Invoke: Validate Payment (Sub-flow)",
        "code" => ~S"""
        # Simulates: sub_flow "payment_validator"
        # Child flow input: customer_id, amount
        # Child flow output: valid, reason
        valid = input["total_amount"] > 0 and input["customer_id"] != nil and
                input["customer_id"] != ""

        payment_result = %{
          "valid" => valid,
          "reason" => if(valid, do: "Payment authorized", else: "Invalid amount or customer"),
          "provider" => "stripe",
          "simulated" => true
        }

        new_state =
          state
          |> Map.put("payment_valid", valid)
          |> Map.put("payment_result", payment_result)

        {input, new_state}
        """
      }),

      # ── n3: Payment Valid? ──
      node("n3", "condition", {490, 250}, %{
        "name" => "Payment Valid?",
        "expression" => ~S"""
        if state["payment_valid"] == true, do: 0, else: 1
        """,
        "branch_labels" => %{"0" => "Valid", "1" => "Failed"}
      }),

      # ── n4: Invoke: Check Inventory (Sub-flow simulation) ──
      # In production: replace with sub_flow node pointing to "inventory_checker" flow.
      # The child flow would receive: items → returns: available (bool), shortage_items (list)
      node("n4", "elixir_code", {710, 150}, %{
        "name" => "Invoke: Check Inventory (Sub-flow)",
        "code" => ~S"""
        # Simulates: sub_flow "inventory_checker"
        # Child flow input: items
        # Child flow output: available, shortage_items
        items = input["items"] || []
        available = length(items) > 0

        inventory_result = %{
          "available" => available,
          "shortage_items" => if(available, do: [], else: ["no_items"]),
          "warehouse" => "wh-us-east-1",
          "simulated" => true
        }

        new_state =
          state
          |> Map.put("inventory_available", available)
          |> Map.put("inventory_result", inventory_result)

        {input, new_state}
        """
      }),

      # ── n5: Inventory Available? ──
      node("n5", "condition", {930, 150}, %{
        "name" => "Inventory Available?",
        "expression" => ~S"""
        if state["inventory_available"] == true, do: 0, else: 1
        """,
        "branch_labels" => %{"0" => "Available", "1" => "Hold"}
      }),

      # ── n6: Aggregate Results ──
      node("n6", "elixir_code", {1150, 80}, %{
        "name" => "Aggregate Results",
        "code" => ~S"""
        new_state = Map.put(state, "order_status", "confirmed")
        {input, new_state}
        """
      }),

      # ── n7: End (Order Confirmed) ──
      node("n7", "end", {1370, 80}, %{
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

      # ── n8: Inventory Unavailable ──
      node("n8", "elixir_code", {1150, 230}, %{
        "name" => "Inventory Unavailable",
        "code" => ~S"""
        {input, Map.put(state, "order_status", "inventory_hold")}
        """
      }),

      # ── n9: End (Inventory Hold) ──
      node("n9", "end", {1370, 230}, %{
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

      # ── n10: Payment Failed ──
      node("n10", "elixir_code", {710, 380}, %{
        "name" => "Payment Failed",
        "code" => ~S"""
        {input, Map.put(state, "order_status", "payment_failed")}
        """
      }),

      # ── n11: Fail (Payment Validation) ──
      node("n11", "fail", {930, 380}, %{
        "name" => "Payment Validation Failed",
        "message" => ~S|"Payment validation failed for order #{input["order_id"]}"|
      })
    ]
  end

  defp connections do
    [
      {"n1", "n2"},
      {"n2", "n3"},
      # Payment valid → check inventory
      {"n3", "n4"},
      {"n4", "n5"},
      # Inventory available → confirmed
      {"n5", "n6"},
      {"n6", "n7"},
      # Inventory hold
      {"n5", 1, "n8"},
      {"n8", "n9"},
      # Payment failed
      {"n3", 1, "n10"},
      {"n10", "n11"}
    ]
  end
end
