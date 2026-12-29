defmodule Blackboex.Samples.FlowTemplates.NotificationFanout do
  @moduledoc """
  Notification Fanout template.

  Receives an internal event and fans out notifications to multiple channels
  (Slack, PagerDuty, email) based on severity, using for_each to iterate over
  the selected channels. Demonstrates the for_each node with HTTP calls.

  ## Flow graph

      Start (event_type, title, message, severity, source_system?)
        → Debug: Log Event
        → Determine Channels (elixir_code — severity determines channel list → state.channels)
        → Send Notifications (for_each over state.channels → POST httpbin per channel)
        → Aggregate Results (elixir_code — count sent, update state)
        → End (response mapping)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the Notification Fanout flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "notification_fanout",
      name: "Notification Fanout",
      description:
        "Fans out event notifications to multiple channels based on severity — uses for_each for parallel dispatch",
      category: "Integrations",
      icon: "hero-megaphone",
      definition: definition()
    }
  end

  @doc false
  @spec definition() :: map()
  def definition, do: definition(nodes(), linear_edges(6))

  defp nodes do
    [
      # ── n1: Start ──
      node("n1", "start", {50, 250}, %{
        "name" => "Start",
        "execution_mode" => "sync",
        "timeout" => 30_000,
        "payload_schema" => [
          field("event_type", "string", true, %{"min_length" => 1}),
          field("title", "string", true, %{"min_length" => 1}),
          field("message", "string", true, %{"min_length" => 1}),
          field("severity", "string", true, %{"min_length" => 1}),
          field("source_system", "string", false)
        ],
        "state_schema" => [
          %{
            "name" => "channels",
            "type" => "array",
            "required" => false,
            "constraints" => %{"item_type" => "string"},
            "initial_value" => []
          },
          variable("notifications_sent", "integer", 0),
          %{
            "name" => "results",
            "type" => "array",
            "required" => false,
            "constraints" => %{"item_type" => "object"},
            "initial_value" => []
          },
          variable("debug_event", "string", nil)
        ]
      }),

      # ── n2: Debug: Log Event ──
      node("n2", "debug", {270, 250}, %{
        "name" => "Debug: Log Event",
        "expression" =>
          ~S|%{"event_type" => input["event_type"], "severity" => input["severity"], "title" => input["title"]}|,
        "log_level" => "info",
        "state_key" => "debug_event"
      }),

      # ── n3: Determine Channels ──
      node("n3", "elixir_code", {490, 250}, %{
        "name" => "Determine Channels",
        "code" => ~S"""
        channels =
          case input["severity"] do
            "critical" -> ["slack-ops", "pagerduty", "email-oncall"]
            "high" -> ["slack-ops", "email-team"]
            "medium" -> ["slack-general"]
            _ -> ["slack-general"]
          end

        {input, Map.put(state, "channels", channels)}
        """
      }),

      # ── n4: Send Notifications (for_each) ──
      node("n4", "for_each", {710, 250}, %{
        "name" => "Send Notifications",
        "source_expression" => ~S'Map.get(state, "channels", [])',
        "body_code" => ~S"""
        %{
          "channel" => item,
          "status" => "sent",
          "timestamp" => DateTime.utc_now() |> DateTime.to_iso8601()
        }
        """,
        "item_variable" => "item",
        "accumulator" => "results",
        "batch_size" => 10
      }),

      # ── n5: Aggregate Results ──
      node("n5", "elixir_code", {930, 250}, %{
        "name" => "Aggregate Results",
        "code" => ~S"""
        results = state["results"] || []
        sent = length(results)
        {input, Map.put(state, "notifications_sent", sent)}
        """
      }),

      # ── n6: End ──
      node("n6", "end", {1150, 250}, %{
        "name" => "End",
        "response_schema" => [
          field("channels", "array", true, %{"item_type" => "string"}),
          field("notifications_sent", "integer", true),
          field("results", "array", true, %{"item_type" => "object"})
        ],
        "response_mapping" => [
          mapping("channels"),
          mapping("notifications_sent"),
          mapping("results")
        ]
      })
    ]
  end
end
