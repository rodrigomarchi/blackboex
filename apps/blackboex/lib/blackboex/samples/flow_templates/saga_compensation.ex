defmodule Blackboex.Samples.FlowTemplates.SagaCompensation do
  @moduledoc """
  Saga / Distributed Transaction with Compensation template.

  Executes a multi-step transaction: reserve inventory → charge payment →
  create shipment. On any step failure, runs compensating API calls in reverse
  order to undo completed steps. This is Temporal's primary canonical pattern
  for distributed systems.

  ## Flow graph

      Start (order_id, customer_id, amount, items, simulate_failure_at?)
        → Step 1: Reserve Inventory (elixir_code — sets inventory_reserved)
        → Inventory OK? (condition: 2-way)
          → Port 0 (ok): Step 2: Charge Payment
              → Payment OK? (condition: 2-way)
                → Port 0 (ok): Step 3: Create Shipment
                    → Shipment OK? (condition: 2-way)
                      → Port 0 (ok): Complete Saga → End (Success)
                      → Port 1 (fail): Compensate: Cancel Shipment
                          → Undo Shipment API → Compensate: Refund Payment
                          → Refund API → Compensate: Release Inventory
                          → Release Inventory API → Mark Saga Failed → Fail
                → Port 1 (fail): Compensate: Refund Only → Refund API (No Shipment)
                    → Mark Saga Failed (Payment Step) → Fail (Payment Step)
          → Port 1 (fail): Mark Saga Failed (Inventory) → Fail (Inventory)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the Saga Compensation flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "saga_compensation",
      name: "Saga / Distributed Transaction with Compensation",
      description:
        "Multi-step transaction with automatic rollback — reserve inventory, charge payment, create shipment",
      category: "API Infrastructure",
      icon: "hero-arrow-path",
      definition: definition()
    }
  end

  @doc false
  @spec definition() :: map()
  def definition, do: definition(nodes(), edges(connections()))

  defp nodes do
    [
      # ── n1: Start ──
      node("n1", "start", {50, 300}, %{
        "name" => "Start",
        "execution_mode" => "sync",
        "timeout" => 60_000,
        "payload_schema" => [
          field("order_id", "string", true, %{"min_length" => 1}),
          field("customer_id", "string", true),
          field("amount", "integer", true),
          field("items", "array", true, %{"item_type" => "object"}),
          field("simulate_failure_at", "string", false)
        ],
        "state_schema" => [
          variable("inventory_reserved", "boolean", false),
          variable("payment_charged", "boolean", false),
          variable("shipment_created", "boolean", false),
          variable("compensation_ran", "boolean", false),
          variable("failed_step", "string", ""),
          variable("saga_status", "string", "running")
        ]
      }),

      # ── n2: Step 1: Reserve Inventory ──
      node("n2", "elixir_code", {270, 300}, %{
        "name" => "Step 1: Reserve Inventory",
        "code" => ~S"""
        # The API calls below replace the input, so what they need goes in the state
        state = Map.merge(state, Map.take(input, ["order_id", "amount"]))

        if input["simulate_failure_at"] == "inventory" do
          {input, Map.put(state, "failed_step", "Inventory")}
        else
          {input, Map.put(state, "inventory_reserved", true)}
        end
        """
      }),

      # ── n3: Inventory OK? ──
      node("n3", "condition", {490, 300}, %{
        "name" => "Inventory OK?",
        "expression" => ~S"""
        if state["inventory_reserved"] == true, do: 0, else: 1
        """,
        "branch_labels" => %{"0" => "Reserved", "1" => "Failed"}
      }),

      # ── n4: Step 2: Charge Payment ──
      node("n4", "elixir_code", {710, 200}, %{
        "name" => "Step 2: Charge Payment",
        "code" => ~S"""
        if input["simulate_failure_at"] == "payment" do
          {input, Map.put(state, "failed_step", "Payment")}
        else
          {input, Map.put(state, "payment_charged", true)}
        end
        """
      }),

      # ── n5: Payment OK? ──
      node("n5", "condition", {930, 200}, %{
        "name" => "Payment OK?",
        "expression" => ~S"""
        if state["payment_charged"] == true, do: 0, else: 1
        """,
        "branch_labels" => %{"0" => "Charged", "1" => "Failed"}
      }),

      # ── n6: Step 3: Create Shipment ──
      node("n6", "elixir_code", {1150, 100}, %{
        "name" => "Step 3: Create Shipment",
        "code" => ~S"""
        if input["simulate_failure_at"] == "shipment" do
          {input, Map.put(state, "failed_step", "Shipment")}
        else
          {input, Map.put(state, "shipment_created", true)}
        end
        """
      }),

      # ── n7: Shipment OK? ──
      node("n7", "condition", {1370, 100}, %{
        "name" => "Shipment OK?",
        "expression" => ~S"""
        if state["shipment_created"] == true, do: 0, else: 1
        """,
        "branch_labels" => %{"0" => "Created", "1" => "Failed"}
      }),

      # ── n8: Complete Saga ──
      node("n8", "elixir_code", {1590, 50}, %{
        "name" => "Complete Saga",
        "code" => ~S"""
        {input, Map.put(state, "saga_status", "completed")}
        """
      }),

      # ── n9: End (Success) ──
      node("n9", "end", {1790, 50}, %{
        "name" => "End (Success)",
        "response_schema" => [
          field("saga_status", "string", true),
          field("inventory_reserved", "boolean", true),
          field("payment_charged", "boolean", true),
          field("shipment_created", "boolean", true)
        ],
        "response_mapping" => [
          mapping("saga_status"),
          mapping("inventory_reserved"),
          mapping("payment_charged"),
          mapping("shipment_created")
        ]
      }),

      # ── n10: Compensate: Cancel Shipment Reservation ──
      node("n10", "elixir_code", {1590, 200}, %{
        "name" => "Compensate: Cancel Shipment Reservation",
        "code" => ~S"""
        {input, Map.put(state, "shipment_created", false)}
        """
      }),

      # ── n11: Call: Undo Shipment API ──
      node("n11", "http_request", {1790, 200}, %{
        "name" => "Call: Undo Shipment API",
        "method" => "POST",
        "url" => "https://httpbin.org/post",
        "headers" => %{"content-type" => "application/json"},
        "body_template" => ~S|{"action": "cancel_shipment", "order_id": "{{state.order_id}}"}|,
        "timeout_ms" => 10_000,
        "max_retries" => 2,
        "expected_status" => [200]
      }),

      # ── n12: Compensate: Refund Payment ──
      node("n12", "elixir_code", {1990, 200}, %{
        "name" => "Compensate: Refund Payment",
        "code" => ~S"""
        {input, Map.put(state, "payment_charged", false)}
        """
      }),

      # ── n13: Call: Refund API ──
      node("n13", "http_request", {2190, 200}, %{
        "name" => "Call: Refund API",
        "method" => "POST",
        "url" => "https://httpbin.org/post",
        "headers" => %{"content-type" => "application/json"},
        "body_template" =>
          ~S|{"action": "refund_payment", "order_id": "{{state.order_id}}", "amount": {{state.amount}}}|,
        "timeout_ms" => 10_000,
        "max_retries" => 2,
        "expected_status" => [200]
      }),

      # ── n14: Compensate: Release Inventory ──
      node("n14", "elixir_code", {2390, 200}, %{
        "name" => "Compensate: Release Inventory",
        "code" => ~S"""
        {input, Map.put(state, "inventory_reserved", false)}
        """
      }),

      # ── n15: Call: Release Inventory API ──
      node("n15", "http_request", {2590, 200}, %{
        "name" => "Call: Release Inventory API",
        "method" => "POST",
        "url" => "https://httpbin.org/post",
        "headers" => %{"content-type" => "application/json"},
        "body_template" => ~S|{"action": "release_inventory", "order_id": "{{state.order_id}}"}|,
        "timeout_ms" => 10_000,
        "max_retries" => 2,
        "expected_status" => [200]
      }),

      # ── n16: Mark Saga Failed (Full Compensation) ──
      node("n16", "elixir_code", {2790, 200}, %{
        "name" => "Mark Saga Failed",
        "code" => ~S"""
        new_state =
          state
          |> Map.put("saga_status", "compensated")
          |> Map.put("compensation_ran", true)

        {input, new_state}
        """
      }),

      # ── n17: Saga Failed (Shipment) ──
      node("n17", "fail", {2990, 200}, %{
        "name" => "Saga Failed",
        "message" =>
          ~S|"Saga failed at step: #{state["failed_step"]} for order #{state["order_id"]}"|
      }),

      # ── n18: Compensate: Refund Only (payment charged, shipment not created) ──
      node("n18", "elixir_code", {1150, 300}, %{
        "name" => "Compensate: Refund Only",
        "code" => ~S"""
        {input, Map.put(state, "payment_charged", false)}
        """
      }),

      # ── n19: Call: Refund API (No Shipment) ──
      node("n19", "http_request", {1370, 300}, %{
        "name" => "Call: Refund API (No Shipment)",
        "method" => "POST",
        "url" => "https://httpbin.org/post",
        "headers" => %{"content-type" => "application/json"},
        "body_template" =>
          ~S|{"action": "refund_payment", "order_id": "{{state.order_id}}", "amount": {{state.amount}}, "shipment_existed": false}|,
        "timeout_ms" => 10_000,
        "max_retries" => 2,
        "expected_status" => [200]
      }),

      # ── n20: Mark Saga Failed (Payment Step) ──
      node("n20", "elixir_code", {1590, 300}, %{
        "name" => "Mark Saga Failed (Payment Step)",
        "code" => ~S"""
        new_state =
          state
          |> Map.put("saga_status", "compensated")
          |> Map.put("compensation_ran", true)

        {input, new_state}
        """
      }),

      # ── n21: Fail (Payment Step) ──
      node("n21", "fail", {1790, 300}, %{
        "name" => "Saga Failed (Payment Step)",
        "message" =>
          ~S|"Saga failed at step: #{state["failed_step"]} for order #{state["order_id"]}"|
      }),

      # ── n22: Mark Saga Failed (Inventory Step) ──
      node("n22", "elixir_code", {710, 450}, %{
        "name" => "Mark Saga Failed (Inventory Step)",
        "code" => ~S"""
        new_state =
          state
          |> Map.put("saga_status", "failed")
          |> Map.put("compensation_ran", false)

        {input, new_state}
        """
      }),

      # ── n23: Fail (Inventory Step) ──
      node("n23", "fail", {930, 450}, %{
        "name" => "Saga Failed (Inventory Step)",
        "message" =>
          ~S|"Saga failed at step: #{state["failed_step"]} for order #{state["order_id"]}"|
      })
    ]
  end

  defp connections do
    [
      {"n1", "n2"},
      {"n2", "n3"},
      # Inventory OK → payment
      {"n3", "n4"},
      {"n4", "n5"},
      # Inventory Failed → mark + fail
      {"n3", 1, "n22"},
      {"n22", "n23"},
      # Payment OK → shipment
      {"n5", "n6"},
      {"n6", "n7"},
      # Payment Failed → refund only compensation
      {"n5", 1, "n18"},
      {"n18", "n19"},
      {"n19", "n20"},
      {"n20", "n21"},
      # Shipment OK → complete saga
      {"n7", "n8"},
      {"n8", "n9"},
      # Shipment Failed → full compensation chain
      {"n7", 1, "n10"},
      {"n10", "n11"},
      {"n11", "n12"},
      {"n12", "n13"},
      {"n13", "n14"},
      {"n14", "n15"},
      {"n15", "n16"},
      {"n16", "n17"}
    ]
  end
end
