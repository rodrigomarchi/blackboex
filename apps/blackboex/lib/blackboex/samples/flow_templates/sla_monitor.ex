defmodule Blackboex.Samples.FlowTemplates.SlaMonitor do
  @moduledoc """
  SLA Breach Monitor template.

  Receives a list of open support tickets, iterates over them with for_each
  to identify SLA breaches based on ticket age vs. priority threshold, then
  sends a breach report if any are found. Distinct from escalation_approval —
  this is time-SLA-gated (automatic), not human-approval-gated.

  ## Flow graph

      Start (tickets: array, sla_thresholds?: object)
        → Init Report (elixir_code — set total_tickets, report_generated_at)
        → Check Each Ticket (for_each — compute breach per ticket → state.processed)
        → Aggregate Breaches (elixir_code — count breached, set breached_count)
        → Any Breaches? (condition: 2-way)
          → Port 0 (breaches found): Send Breach Report (http_request) → End (Breaches Found)
          → Port 1 (all clear):      End (All Clear)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the SLA Monitor flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "sla_monitor",
      name: "SLA Breach Monitor",
      description:
        "Scans open tickets for SLA breaches by priority threshold and sends a breach report",
      category: "DevOps & Monitoring",
      icon: "hero-clock",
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
          field("tickets", "array", true, %{"item_type" => "object"}),
          field("sla_thresholds", "object", false)
        ],
        "state_schema" => [
          variable("total_tickets", "integer", 0),
          variable("breached_count", "integer", 0),
          %{
            "name" => "processed",
            "type" => "array",
            "required" => false,
            "constraints" => %{"item_type" => "object"},
            "initial_value" => []
          },
          variable("report_generated_at", "string", ""),
          variable("sla_thresholds", "object", %{})
        ]
      }),

      # ── n2: Init Report ──
      node("n2", "elixir_code", {270, 250}, %{
        "name" => "Init Report",
        "code" => ~S"""
        tickets = input["tickets"] || []
        thresholds = input["sla_thresholds"] || %{"critical" => 1, "high" => 4, "normal" => 24}
        ts = DateTime.utc_now() |> DateTime.to_iso8601()

        new_state =
          state
          |> Map.put("total_tickets", length(tickets))
          |> Map.put("report_generated_at", ts)
          |> Map.put("sla_thresholds", thresholds)

        {input, new_state}
        """
      }),

      # ── n3: Check Each Ticket (for_each) ──
      node("n3", "for_each", {490, 250}, %{
        "name" => "Check Each Ticket",
        "source_expression" => ~S'input["tickets"] || []',
        "body_code" => ~S"""
        thresholds = state["sla_thresholds"] || %{"critical" => 1, "high" => 4, "normal" => 24}
        priority = item["priority"] || "normal"
        threshold = Map.get(thresholds, priority, 24)
        age = item["age_hours"] || 0
        breached = age > threshold

        Map.put(item, "breached", breached)
        """,
        "item_variable" => "item",
        "accumulator" => "processed",
        "batch_size" => 50
      }),

      # ── n4: Aggregate Breaches ──
      node("n4", "elixir_code", {710, 250}, %{
        "name" => "Aggregate Breaches",
        "code" => ~S"""
        processed = state["processed"] || []
        breached = Enum.count(processed, fn t -> t["breached"] == true end)
        {input, Map.put(state, "breached_count", breached)}
        """
      }),

      # ── n5: Any Breaches? (2-way condition) ──
      node("n5", "condition", {930, 250}, %{
        "name" => "Any Breaches?",
        "expression" => ~S"""
        if state["breached_count"] > 0, do: 0, else: 1
        """,
        "branch_labels" => %{
          "0" => "Breaches Found",
          "1" => "All Clear"
        }
      }),

      # ── n6: Send Breach Report ──
      node("n6", "http_request", {1150, 100}, %{
        "name" => "Send Breach Report",
        "method" => "POST",
        "url" => "https://httpbin.org/post",
        "headers" => %{"content-type" => "application/json"},
        "body_template" =>
          ~S|{"alert": "SLA Breach", "breached_count": {{state.breached_count}}, "total_tickets": {{state.total_tickets}}, "generated_at": "{{state.report_generated_at}}"}|,
        "timeout_ms" => 10_000,
        "max_retries" => 1,
        "expected_status" => [200]
      }),

      # ── n7: End (Breaches Found) ──
      node("n7", "end", {1370, 100}, %{
        "name" => "End (Breaches Found)",
        "response_schema" => [
          field("total_tickets", "integer", true),
          field("breached_count", "integer", true),
          field("report_generated_at", "string", true)
        ],
        "response_mapping" => [
          mapping("total_tickets"),
          mapping("breached_count"),
          mapping("report_generated_at")
        ]
      }),

      # ── n8: End (All Clear) ──
      node("n8", "end", {1150, 400}, %{
        "name" => "End (All Clear)",
        "response_schema" => [
          field("total_tickets", "integer", true),
          field("breached_count", "integer", true),
          field("report_generated_at", "string", true)
        ],
        "response_mapping" => [
          mapping("total_tickets"),
          mapping("breached_count"),
          mapping("report_generated_at")
        ]
      })
    ]
  end

  defp connections do
    [
      {"n1", "n2"},
      {"n2", "n3"},
      {"n3", "n4"},
      {"n4", "n5"},
      # Breaches found branch
      {"n5", "n6"},
      {"n6", "n7"},
      # All clear branch
      {"n5", 1, "n8"}
    ]
  end
end
