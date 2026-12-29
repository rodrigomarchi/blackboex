defmodule Blackboex.Samples.FlowTemplates.OrderProcessor do
  @moduledoc """
  Order Processor template.

  A 3-way branching flow that routes orders by priority and calculates
  shipping/pricing differently per branch. Tests multi-branch conditions
  with business logic in each path.

  ## Flow graph

      Start (item, quantity, priority)
        → Calculate Base (elixir_code)
        → Route by Priority (condition: 3-way)
          → Port 0: Express Processing (elixir_code) → End (Express)
          → Port 1: Standard Processing (elixir_code) → End (Standard)
          → Port 2: Invalid Order (elixir_code) → End (Error)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the Order Processor flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "order_processor",
      name: "Order Processor",
      description:
        "A 3-way branching flow that routes orders by priority — tests multi-branch conditions with business logic",
      category: "Integrations",
      icon: "hero-shopping-cart",
      definition: definition()
    }
  end

  @doc "Returns the raw BlackboexFlow definition map."
  @spec definition() :: map()
  def definition,
    do:
      definition(
        nodes(),
        edges([
          {"n1", "n2"},
          {"n2", "n3"},
          {"n3", "n4"},
          {"n3", 1, "n5"},
          {"n3", 2, "n6"},
          {"n4", "n7"},
          {"n5", "n8"},
          {"n6", "n9"}
        ])
      )

  defp nodes do
    [
      # ── n1: Start ──
      node("n1", "start", {50, 300}, %{
        "name" => "Start",
        "execution_mode" => "sync",
        "timeout" => 10_000,
        "payload_schema" => [
          field("item", "string", true, %{"min_length" => 1}),
          field("quantity", "integer", true),
          field("priority", "string", true, %{"min_length" => 1})
        ],
        "state_schema" => [
          variable("base_price", "float", 0.0),
          variable("shipping", "float", 0.0),
          variable("total", "float", 0.0),
          variable("status", "string", "pending"),
          variable("delivery_days", "integer", 0)
        ]
      }),

      # ── n2: Calculate Base Price ──
      node("n2", "elixir_code", {280, 300}, %{
        "name" => "Calculate Base",
        "code" => ~S"""
        quantity = input["quantity"]
        base_price = quantity * 10.0
        {input, Map.put(state, "base_price", base_price)}
        """
      }),

      # ── n3: Route by Priority ──
      node("n3", "condition", {510, 300}, %{
        "name" => "Route by Priority",
        "expression" => ~S"""
        case input["priority"] do
          "express" -> 0
          "standard" -> 1
          _ -> 2
        end
        """,
        "branch_labels" => %{
          "0" => "Express",
          "1" => "Standard",
          "2" => "Invalid"
        }
      }),

      # ── n4: Express Processing ──
      node("n4", "elixir_code", {780, 100}, %{
        "name" => "Express Processing",
        "code" => ~S"""
        base = state["base_price"]
        shipping = 25.0
        total = base + shipping

        new_state = state
          |> Map.put("shipping", shipping)
          |> Map.put("total", total)
          |> Map.put("status", "express_confirmed")
          |> Map.put("delivery_days", 1)

        {input, new_state}
        """
      }),

      # ── n5: Standard Processing ──
      node("n5", "elixir_code", {780, 300}, %{
        "name" => "Standard Processing",
        "code" => ~S"""
        base = state["base_price"]
        shipping = 5.0
        total = base + shipping

        new_state = state
          |> Map.put("shipping", shipping)
          |> Map.put("total", total)
          |> Map.put("status", "standard_confirmed")
          |> Map.put("delivery_days", 5)

        {input, new_state}
        """
      }),

      # ── n6: Invalid Order ──
      node("n6", "elixir_code", {780, 500}, %{
        "name" => "Invalid Order",
        "code" => ~S"""
        new_state = state
          |> Map.put("status", "rejected")
          |> Map.put("total", 0.0)

        {%{"error" => "Invalid priority: #{input["priority"]}"}, new_state}
        """
      }),

      # ── End nodes ──
      node("n7", "end", {1050, 100}, %{
        "name" => "End (Express)",
        "response_schema" => [
          field("status", "string", true),
          field("total", "float", true),
          field("delivery_days", "integer", true)
        ],
        "response_mapping" => [
          mapping("status"),
          mapping("total"),
          mapping("delivery_days")
        ]
      }),
      node("n8", "end", {1050, 300}, %{
        "name" => "End (Standard)",
        "response_schema" => [
          field("status", "string", true),
          field("total", "float", true),
          field("delivery_days", "integer", true)
        ],
        "response_mapping" => [
          mapping("status"),
          mapping("total"),
          mapping("delivery_days")
        ]
      }),
      node("n9", "end", {1050, 500}, %{"name" => "End (Error)"})
    ]
  end
end
