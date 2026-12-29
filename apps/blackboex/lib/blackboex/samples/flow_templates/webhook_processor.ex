defmodule Blackboex.Samples.FlowTemplates.WebhookProcessor do
  @moduledoc """
  Webhook Event Processor template.

  A real-world webhook event processing pipeline that receives webhook events,
  validates them, and routes processing based on event type, with debug logging
  and error handling.

  ## Flow graph

      Start → Debug: Log Event → Validate Event (skippable) → Route by Type (3-way)
        → Branch 0 (order):   Process Order → Delay → End (Order)
        → Branch 1 (payment): Process Payment → End (Payment)
        → Branch 2 (unknown): Fail
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the Webhook Processor flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "webhook_processor",
      name: "Webhook Processor",
      description:
        "Real-world webhook event processing pipeline with validation, routing, and error handling",
      category: "Advanced",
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
      node("n1", "start", {50, 250}, %{
        "name" => "Start",
        "execution_mode" => "sync",
        "timeout" => 30_000,
        "payload_schema" => [
          field("event_type", "string", true),
          field("payload", "object", false),
          field("timestamp", "string", false)
        ],
        "state_schema" => [
          variable("event_type", "string", ""),
          variable("processed", "boolean", false),
          variable("debug_event", "string", nil)
        ]
      }),

      # ── n2: Debug: Log Event ──
      node("n2", "debug", {250, 250}, %{
        "name" => "Debug: Log Event",
        "expression" =>
          ~S|%{"type" => input["event_type"], "timestamp" => input["timestamp"], "has_payload" => input["payload"] != nil}|,
        "log_level" => "info",
        "state_key" => "debug_event"
      }),

      # ── n3: Validate Event (with skip_condition) ──
      node("n3", "elixir_code", {450, 250}, %{
        "name" => "Validate Event",
        "skip_condition" => ~S|input["event_type"] == "test"|,
        "code" => ~S"""
        event_type = input["event_type"]
        valid_types = ["order.created", "payment.received", "test"]

        if event_type in valid_types do
          result = %{"event_type" => event_type, "payload" => input["payload"], "valid" => true}
          {result, Map.put(state, "event_type", event_type)}
        else
          result = %{"event_type" => event_type, "valid" => false, "error" => "Unknown event type: #{event_type}"}
          {result, Map.put(state, "event_type", event_type)}
        end
        """
      }),

      # ── n4: Route by Type (3-way condition) ──
      node("n4", "condition", {650, 250}, %{
        "name" => "Route by Type",
        "expression" => ~S"""
        cond do
          input["event_type"] == "order.created" or input["event_type"] == "test" -> 0
          input["event_type"] == "payment.received" -> 1
          true -> 2
        end
        """,
        "branch_labels" => %{
          "0" => "Order",
          "1" => "Payment",
          "2" => "Unknown"
        }
      }),

      # ── n5: Process Order (Branch 0) ──
      node("n5", "elixir_code", {900, 100}, %{
        "name" => "Process Order",
        "code" => ~S"""
        payload = input["payload"] || %{}
        result = %{
          "action" => "order_processed",
          "order_id" => payload["id"] || "unknown",
          "amount" => payload["amount"] || 0
        }
        {result, Map.put(state, "processed", true)}
        """
      }),

      # ── n6: Delay (Branch 0, after Process Order) ──
      node("n6", "delay", {1100, 100}, %{
        "name" => "Delay",
        "duration_ms" => 10,
        "max_duration_ms" => 1_000
      }),

      # ── n7: End (Order) ──
      node("n7", "end", {1300, 100}, %{"name" => "End (Order)"}),

      # ── n8: Process Payment (Branch 1) ──
      node("n8", "elixir_code", {900, 300}, %{
        "name" => "Process Payment",
        "code" => ~S"""
        payload = input["payload"] || %{}
        result = %{
          "action" => "payment_processed",
          "payment_id" => payload["id"] || "unknown",
          "status" => "confirmed"
        }
        {result, Map.put(state, "processed", true)}
        """
      }),

      # ── n9: End (Payment) ──
      node("n9", "end", {1100, 300}, %{"name" => "End (Payment)"}),

      # ── n10: Fail (Branch 2 — Unknown event type) ──
      node("n10", "fail", {900, 500}, %{
        "name" => "Fail",
        "message" => ~S("Unsupported event type: #{input["event_type"] || state["event_type"]}"),
        "include_state" => false
      })
    ]
  end

  defp connections do
    [
      # Start → Debug: Log Event
      {"n1", "n2"},
      # Debug: Log Event → Validate Event
      {"n2", "n3"},
      # Validate Event → Route by Type
      {"n3", "n4"},
      # Route by Type → Process Order (port 0)
      {"n4", "n5"},
      # Route by Type → Process Payment (port 1)
      {"n4", 1, "n8"},
      # Route by Type → Fail (port 2)
      {"n4", 2, "n10"},
      # Process Order → Delay
      {"n5", "n6"},
      # Delay → End (Order)
      {"n6", "n7"},
      # Process Payment → End (Payment)
      {"n8", "n9"}
    ]
  end
end
