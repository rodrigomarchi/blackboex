defmodule Blackboex.Samples.FlowTemplates.AllNodesDemo do
  @moduledoc """
  All Nodes Demo template.

  An 11-node flow that exercises all 9 node types available in the flow executor:
  start, elixir_code, condition, end, http_request, delay, sub_flow, for_each, webhook_wait.

  ## Flow graph

      n1: Start (name, email, items, needs_approval)
        → n2: Prepare Greeting (elixir_code)
        → n3: Needs Approval? (condition)

      Branch 0 — Needs Approval:
        → n4: Wait for Approval (webhook_wait)
        → n11: Read Answer (elixir_code)
        → n5: Process Items (for_each)
        → n6: End (answered)

      Branch 1 — Auto Approve:
        → n7: Fetch External Data (http_request)
        → n8: Brief Delay (delay)
        → n9: Send Notification (sub_flow)
        → n10: End (auto-approved)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the All Nodes Demo flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "all_nodes_demo",
      name: "All Nodes Demo",
      description:
        "An 11-node flow exercising all 9 node types: start, elixir_code, condition, end, http_request, delay, sub_flow, for_each, webhook_wait",
      category: "Getting Started",
      icon: "hero-squares-2x2",
      definition: definition()
    }
  end

  @doc "Returns the raw BlackboexFlow definition map."
  @spec definition() :: map()
  def definition, do: definition(nodes(), edges(connections()))

  defp nodes do
    [
      # ── n1: Start ──
      node("n1", "start", {50, 350}, %{
        "name" => "Start",
        "execution_mode" => "sync",
        "timeout" => 60_000,
        "payload_schema" => [
          field("name", "string", true, %{"min_length" => 1}),
          field("email", "string", false),
          field("items", "array", false, %{"item_type" => "string"}),
          field("needs_approval", "boolean", true)
        ],
        "state_schema" => [
          variable("greeting", "string", ""),
          %{
            "name" => "processed_items",
            "type" => "array",
            "required" => false,
            "constraints" => %{"item_type" => "string"},
            "initial_value" => []
          },
          variable("approval_status", "string", "pending")
        ]
      }),

      # ── n2: Prepare Greeting (elixir_code) ──
      node("n2", "elixir_code", {280, 350}, %{
        "name" => "Prepare Greeting",
        "code" => ~S"""
        greeting = "Hello, #{input["name"]}!"
        approval_status = if input["needs_approval"], do: "pending", else: "auto_approved"

        new_state = state
          |> Map.put("greeting", greeting)
          |> Map.put("approval_status", approval_status)
          |> Map.put("items", input["items"] || [])
        {input, new_state}
        """
      }),

      # ── n3: Condition — Needs Approval? ──
      node("n3", "condition", {510, 350}, %{
        "name" => "Needs Approval?",
        "expression" => ~S"""
        if input["needs_approval"] == true, do: 0, else: 1
        """,
        "branch_labels" => %{
          "0" => "Needs Approval",
          "1" => "Auto Approve"
        }
      }),

      # ── n4: Wait for Approval (webhook_wait) — Branch 0 ──
      node("n4", "webhook_wait", {780, 150}, %{
        "name" => "Wait for Approval",
        "event_type" => "approval",
        "timeout_ms" => 3_600_000
      }),

      # ── n11: Read Answer (elixir_code) — Branch 0 ──
      node("n11", "elixir_code", {1010, 150}, %{
        "name" => "Read Answer",
        "code" => ~S"""
        status =
          cond do
            input["timed_out"] -> "timed_out"
            input["approved"] == true -> "approved"
            true -> "rejected"
          end

        {input, Map.put(state, "approval_status", status)}
        """
      }),

      # ── n5: Process Items (for_each) — Branch 0 ──
      node("n5", "for_each", {1240, 150}, %{
        "name" => "Process Items",
        "source_expression" => "Map.get(state, \"items\", input[\"items\"] || [])",
        "body_code" => "String.upcase(item)",
        "item_variable" => "item",
        "accumulator" => "processed_items"
      }),

      # ── n6: End (Answered) — Branch 0 ──
      node("n6", "end", {1470, 150}, %{
        "name" => "End (Answered)",
        "response_schema" => [
          field("greeting", "string", true),
          field("processed_items", "array", false, %{"item_type" => "string"}),
          field("approval_status", "string", false)
        ],
        "response_mapping" => [
          mapping("greeting"),
          mapping("processed_items"),
          mapping("approval_status")
        ]
      }),

      # ── n7: Fetch External Data (http_request) — Branch 1 ──
      node("n7", "http_request", {780, 550}, %{
        "name" => "Fetch External Data",
        "method" => "GET",
        "url" => "https://httpbin.org/get",
        "timeout_ms" => 5_000,
        "max_retries" => 1
      }),

      # ── n8: Brief Delay (delay) — Branch 1 ──
      node("n8", "delay", {1010, 550}, %{
        "name" => "Brief Delay",
        "duration_ms" => 500,
        "max_duration_ms" => 5_000
      }),

      # ── n9: Send Notification (sub_flow) — Branch 1 ──
      %{
        "id" => "n9",
        "type" => "sub_flow",
        "position" => %{"x" => 1240, "y" => 550},
        # NOTE: flow_id must be set to a real notification sub-flow UUID before execution.
        # Users should create or select a sub-flow from the properties drawer.
        "data" => %{
          "name" => "Send Notification",
          "flow_id" => "",
          "input_mapping" => %{
            "message" => ~s(state["greeting"]),
            "channel" => ~s("email")
          }
        }
      },

      # ── n10: End (Auto-Approved) — Branch 1 ──
      node("n10", "end", {1470, 550}, %{
        "name" => "End (Auto-Approved)",
        "response_schema" => [
          field("greeting", "string", true),
          field("processed_items", "array", false, %{"item_type" => "string"}),
          field("approval_status", "string", false)
        ],
        "response_mapping" => [
          mapping("greeting"),
          mapping("processed_items"),
          mapping("approval_status")
        ]
      })
    ]
  end

  defp connections do
    [
      # n1 → n2
      {"n1", "n2"},
      # n2 → n3
      {"n2", "n3"},
      # n3 port 0 → n4 (Needs Approval branch)
      {"n3", "n4"},
      # n4 → n11 → n5
      {"n4", "n11"},
      {"n11", "n5"},
      # n5 → n6
      {"n5", "n6"},
      # n3 port 1 → n7 (Auto Approve branch)
      {"n3", 1, "n7"},
      # n7 → n8
      {"n7", "n8"},
      # n8 → n9
      {"n8", "n9"},
      # n9 → n10
      {"n9", "n10"}
    ]
  end
end
