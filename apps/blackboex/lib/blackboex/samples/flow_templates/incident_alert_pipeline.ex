defmodule Blackboex.Samples.FlowTemplates.IncidentAlertPipeline do
  @moduledoc """
  Incident Alert Pipeline template.

  DevOps alert processing pipeline. Deduplicates duplicate alerts, classifies
  severity, and fans out to ticket / notify / log branches depending on
  severity level.

  ## Flow graph

      Start → Debug → Check Dedup → Is Duplicate?
        → 1: End (Skipped)
        → 0: Classify → Route by Severity
            → 0: Format Critical → Notify (http) → End (Critical)
            → 1: Format Warning → End (Warning)
            → 2: End (Info)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the Incident Alert Pipeline flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "incident_alert_pipeline",
      name: "Incident Alert Pipeline",
      description:
        "Dedups, classifies and fans out monitoring alerts to ticket/notification branches",
      category: "DevOps & Monitoring",
      icon: "hero-bell-alert",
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
          {"n6", 1, "n10"},
          {"n10", "n11"},
          {"n6", 2, "n12"},
          {"n4", 1, "n13"}
        ])
      )

  defp nodes do
    [
      node("n1", "start", {50, 300}, %{
        "name" => "Start",
        "execution_mode" => "sync",
        "timeout" => 30_000,
        "payload_schema" => [
          field("alert_name", "string", true, %{"min_length" => 1}),
          field("severity", "string", true, %{"min_length" => 1}),
          field("source", "string", true, %{"min_length" => 1}),
          field("description", "string", false),
          field("fingerprint", "string", false)
        ],
        "state_schema" => [
          variable("alert_id", "string", ""),
          variable("severity_level", "string", ""),
          variable("is_duplicate", "boolean", false),
          variable("ticket_id", "string", ""),
          variable("notification_sent", "boolean", false),
          variable("debug_alert", "string", nil)
        ]
      }),
      node("n2", "debug", {260, 300}, %{
        "name" => "Log Alert",
        "expression" =>
          ~S|%{"alert_name" => input["alert_name"], "severity" => input["severity"], "source" => input["source"]}|,
        "log_level" => "info",
        "state_key" => "debug_alert"
      }),
      node("n3", "elixir_code", {470, 300}, %{
        "name" => "Check Dedup",
        "code" => ~S"""
        fingerprint = input["fingerprint"] || ""
        alert_id =
          if fingerprint != "" do
            fingerprint
          else
            "alert_" <> (input["alert_name"] || "") <> "_" <> (input["source"] || "")
          end

        is_dup = String.starts_with?(fingerprint, "dup_")

        new_state = state
          |> Map.put("alert_id", alert_id)
          |> Map.put("is_duplicate", is_dup)

        result = Map.put(input, "is_duplicate", is_dup)
        {result, new_state}
        """
      }),
      node("n4", "condition", {680, 300}, %{
        "name" => "Is Duplicate?",
        "expression" => ~S|if input["is_duplicate"] == true, do: 1, else: 0|,
        "branch_labels" => %{
          "0" => "New",
          "1" => "Duplicate"
        }
      }),
      node("n5", "elixir_code", {900, 200}, %{
        "name" => "Classify",
        "code" => ~S"""
        severity = input["severity"] || "info"
        level =
          case severity do
            "critical" -> "critical"
            "warning" -> "warning"
            _ -> "info"
          end

        new_state = Map.put(state, "severity_level", level)
        result = Map.put(input, "severity_level", level)
        {result, new_state}
        """
      }),
      node("n6", "condition", {1110, 200}, %{
        "name" => "Route by Severity",
        "expression" => ~S"""
        cond do
          input["severity_level"] == "critical" -> 0
          input["severity_level"] == "warning" -> 1
          true -> 2
        end
        """,
        "branch_labels" => %{
          "0" => "Critical",
          "1" => "Warning",
          "2" => "Info"
        }
      }),
      node("n7", "elixir_code", {1330, 40}, %{
        "name" => "Format Critical",
        "code" => ~S"""
        ticket_id = "tkt_" <> (state["alert_id"] || "unknown")
        new_state = state
          |> Map.put("ticket_id", ticket_id)
          |> Map.put("notification_sent", true)
        {input, new_state}
        """
      }),
      node("n8", "http_request", {1540, 40}, %{
        "name" => "Notify",
        "method" => "POST",
        "url" => "https://httpbin.org/post",
        "headers" => %{"Content-Type" => "application/json"},
        "body_template" => ~S|{"alert": "{{state.alert_id}}", "ticket": "{{state.ticket_id}}"}|,
        "timeout_ms" => 10_000,
        "max_retries" => 1,
        "expected_status" => [200]
      }),
      node("n9", "end", {1760, 40}, %{
        "name" => "End (Critical)",
        "response_schema" => [
          field("alert_id", "string", true),
          field("severity_level", "string", true),
          field("ticket_id", "string", true),
          field("notification_sent", "boolean", true)
        ],
        "response_mapping" => [
          mapping("alert_id"),
          mapping("severity_level"),
          mapping("ticket_id"),
          mapping("notification_sent")
        ]
      }),
      node("n10", "elixir_code", {1330, 200}, %{
        "name" => "Format Warning",
        "code" => ~S"""
        new_state = Map.put(state, "ticket_id", "warn_" <> (state["alert_id"] || ""))
        {input, new_state}
        """
      }),
      node("n11", "end", {1540, 200}, %{
        "name" => "End (Warning)",
        "response_schema" => [
          field("alert_id", "string", true),
          field("severity_level", "string", true)
        ],
        "response_mapping" => [
          mapping("alert_id"),
          mapping("severity_level")
        ]
      }),
      node("n12", "end", {1330, 360}, %{
        "name" => "End (Info)",
        "response_schema" => [
          field("alert_id", "string", true),
          field("severity_level", "string", true)
        ],
        "response_mapping" => [
          mapping("alert_id"),
          mapping("severity_level")
        ]
      }),
      node("n13", "end", {900, 480}, %{
        "name" => "End (Skipped — Duplicate)",
        "response_schema" => [
          field("alert_id", "string", true),
          field("is_duplicate", "boolean", true)
        ],
        "response_mapping" => [
          mapping("alert_id"),
          mapping("is_duplicate")
        ]
      })
    ]
  end
end
