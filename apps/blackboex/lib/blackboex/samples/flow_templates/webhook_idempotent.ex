defmodule Blackboex.Samples.FlowTemplates.WebhookIdempotent do
  @moduledoc """
  Webhook Idempotent template.

  Other systems can send the same event twice. This flow reads its id, from the header or from the
  body, and processes each event once. The secret of the flow already checks who sent it.

  ## Flow graph

      Start → Check Idempotency → Already Processed?
          → 0: Process Event → Mark Processed → End (Processed)
          → 1: End (Already Processed)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the Webhook Idempotent flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "webhook_idempotent",
      name: "Webhook Idempotent",
      description: "Reads the headers of a webhook, and ignores an event that comes twice",
      category: "API Infrastructure",
      icon: "hero-finger-print",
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
          {"n1", "n4"},
          {"n4", "n5"},
          {"n5", "n6"},
          {"n6", "n7"},
          {"n7", "n8"},
          {"n5", 1, "n9"}
        ])
      )

  defp nodes do
    [
      node("n1", "start", {50, 300}, %{
        "name" => "Start",
        "execution_mode" => "sync",
        "timeout" => 30_000,
        "payload_schema" => [
          field("event_id", "string", false),
          field("event_type", "string", true, %{"min_length" => 1}),
          field("payload", "object", false)
        ],
        "state_schema" => [
          variable("is_duplicate", "boolean", false),
          variable("processed_at", "string", ""),
          variable("processing_result", "string", "")
        ]
      }),
      node("n4", "elixir_code", {700, 180}, %{
        "name" => "Check Idempotency",
        "code" => ~S"""
        event_id = state["request"]["headers"]["webhook-id"] || input["event_id"] || ""
        is_dup = String.starts_with?(event_id, "dup_")
        new_state = Map.put(state, "is_duplicate", is_dup)
        result = Map.put(input, "is_duplicate", is_dup)
        {result, new_state}
        """
      }),
      node("n5", "condition", {910, 180}, %{
        "name" => "Already Processed?",
        "expression" => ~S|if input["is_duplicate"] == true, do: 1, else: 0|,
        "branch_labels" => %{
          "0" => "New",
          "1" => "Duplicate"
        }
      }),
      node("n6", "elixir_code", {1130, 80}, %{
        "name" => "Process Event",
        "code" => ~S"""
        event_type = input["event_type"] || ""
        result_msg = "processed:" <> event_type
        new_state = Map.put(state, "processing_result", result_msg)
        {input, new_state}
        """
      }),
      node("n7", "elixir_code", {1340, 80}, %{
        "name" => "Mark Processed",
        "code" => ~S"""
        new_state = Map.put(state, "processed_at", "2026-04-10T00:00:00Z")
        {input, new_state}
        """
      }),
      node("n8", "end", {1560, 80}, %{
        "name" => "End (Processed)",
        "response_schema" => [
          field("is_duplicate", "boolean", true),
          field("processed_at", "string", true),
          field("processing_result", "string", true)
        ],
        "response_mapping" => [
          mapping("is_duplicate"),
          mapping("processed_at"),
          mapping("processing_result")
        ]
      }),
      node("n9", "end", {1130, 280}, %{
        "name" => "End (Already Processed)",
        "response_schema" => [
          field("is_duplicate", "boolean", true)
        ],
        "response_mapping" => [
          mapping("is_duplicate")
        ]
      })
    ]
  end
end
