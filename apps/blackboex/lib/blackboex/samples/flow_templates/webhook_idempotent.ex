defmodule Blackboex.Samples.FlowTemplates.WebhookIdempotent do
  @moduledoc """
  Webhook Idempotent template.

  Other systems can send the same event twice. This flow reads its id, from the header or from the
  body, and keeps it in a table, so it processes each event once. The secret of the flow already
  checks who sent it. When a later step fails, the event leaves the table, and can come again.

  ## Flow graph

      Start → Read Event Id → Look for It → Already Processed?
          → 0: Remember It → Process Event → End (Processed)
          → 1: Repeated Event → End (Already Processed)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the Webhook Idempotent flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "webhook_idempotent",
      name: "Webhook Idempotent",
      description: "Keeps the id of each event in a table, and ignores one that comes twice",
      category: "API Infrastructure",
      icon: "hero-finger-print",
      definition: definition(),
      needs: %{
        tables: [
          %{
            slug: "processed-events",
            name: "Processed events",
            description: "The events that a webhook already processed, so none runs twice.",
            columns: [
              %{name: "event_id", type: "text", required: true, unique: true},
              %{name: "event_type", type: "text"}
            ]
          }
        ]
      }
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
          {"n4", 1, "n8"},
          {"n8", "n9"}
        ])
      )

  defp nodes do
    [
      node("n1", "start", {50, 260}, %{
        "name" => "Start",
        "execution_mode" => "sync",
        "timeout" => 30_000,
        "payload_schema" => [
          field("event_id", "string", false),
          field("event_type", "string", true, %{"min_length" => 1}),
          field("payload", "object", false)
        ],
        "state_schema" => [
          variable("event_id", "string", ""),
          variable("event_type", "string", ""),
          variable("is_duplicate", "boolean", false),
          variable("processed_at", "string", ""),
          variable("processing_result", "string", "")
        ]
      }),
      node("n2", "elixir_code", {270, 260}, %{
        "name" => "Read Event Id",
        "code" => ~S"""
        event_id = state["request"]["headers"]["webhook-id"] || input["event_id"] || ""
        if event_id == "", do: raise("The event has no id")

        {input, Map.merge(state, %{"event_id" => event_id, "event_type" => input["event_type"]})}
        """
      }),
      node("n3", "table", {490, 260}, %{
        "name" => "Look for It",
        "table_id" => "processed-events",
        "operation" => "find",
        "filters" => [
          %{"column" => "event_id", "operator" => "eq", "value" => "{{state.event_id}}"}
        ],
        "state_key" => "seen"
      }),
      node("n4", "condition", {710, 260}, %{
        "name" => "Already Processed?",
        "expression" => ~S|if input == [], do: 0, else: 1|,
        "branch_labels" => %{"0" => "New", "1" => "Repeated"}
      }),
      node("n5", "table", {930, 140}, %{
        "name" => "Remember It",
        "table_id" => "processed-events",
        "operation" => "insert",
        "values" => %{"event_id" => "{{state.event_id}}", "event_type" => "{{state.event_type}}"},
        "undo" => true,
        "state_key" => "event"
      }),
      node("n6", "elixir_code", {1150, 140}, %{
        "name" => "Process Event",
        "code" => ~S"""
        # Put here what the event has to do
        result = "processed:" <> state["event_type"]

        {input,
         Map.merge(state, %{
           "processing_result" => result,
           "processed_at" => state["event"]["inserted_at"]
         })}
        """
      }),
      node("n7", "end", {1370, 140}, %{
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
      node("n8", "elixir_code", {930, 380}, %{
        "name" => "Repeated Event",
        "code" => ~S|{input, Map.put(state, "is_duplicate", true)}|
      }),
      node("n9", "end", {1150, 380}, %{
        "name" => "End (Already Processed)",
        "response_schema" => [field("is_duplicate", "boolean", true)],
        "response_mapping" => [mapping("is_duplicate")]
      })
    ]
  end
end
