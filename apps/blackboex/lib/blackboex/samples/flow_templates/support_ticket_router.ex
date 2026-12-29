defmodule Blackboex.Samples.FlowTemplates.SupportTicketRouter do
  @moduledoc """
  Support Ticket Router template.

  Classifies inbound support tickets by keyword, assigns a priority score based
  on urgency + category + body length, and routes them to critical / normal /
  backlog branches.

  ## Flow graph

      Start → Classify Ticket → Assign Priority → Route by Priority (3-way)
        → 0 (critical): Format Critical → End (Critical)
        → 1 (normal):   Format Normal   → End (Normal)
        → 2 (low):      Format Low      → End (Low)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the Support Ticket Router flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "support_ticket_router",
      name: "Support Ticket Router",
      description: "Classifies and prioritises support tickets, routing them to the right team",
      category: "Customer Support",
      icon: "hero-ticket",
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
          {"n4", 1, "n7"},
          {"n7", "n8"},
          {"n4", 2, "n9"},
          {"n9", "n10"}
        ])
      )

  defp nodes do
    [
      node("n1", "start", {50, 250}, %{
        "name" => "Start",
        "execution_mode" => "sync",
        "timeout" => 30_000,
        "payload_schema" => [
          field("subject", "string", true, %{"min_length" => 1}),
          field("body", "string", true, %{"min_length" => 1}),
          field("sender_email", "string", true, %{"min_length" => 1}),
          field("urgency", "string", false)
        ],
        "state_schema" => [
          variable("category", "string", "general"),
          variable("priority", "string", "normal"),
          variable("score", "integer", 0),
          variable("assigned_team", "string", ""),
          variable("status", "string", "")
        ]
      }),
      node("n2", "elixir_code", {260, 250}, %{
        "name" => "Classify Ticket",
        "code" => ~S"""
        subject = String.downcase(input["subject"] || "")
        body = String.downcase(input["body"] || "")
        text = subject <> " " <> body

        category =
          cond do
            String.contains?(text, "bug") or String.contains?(text, "error") or String.contains?(text, "crash") ->
              "engineering"
            String.contains?(text, "billing") or String.contains?(text, "invoice") or String.contains?(text, "charge") ->
              "billing"
            String.contains?(text, "cancel") or String.contains?(text, "refund") ->
              "retention"
            true ->
              "general"
          end

        new_state = Map.put(state, "category", category)
        result = Map.put(input, "category", category)
        {result, new_state}
        """
      }),
      node("n3", "elixir_code", {470, 250}, %{
        "name" => "Assign Priority",
        "code" => ~S"""
        category = state["category"] || "general"
        urgency = input["urgency"] || "normal"
        body_len = String.length(input["body"] || "")

        score = 0
        score = if urgency == "critical", do: score + 50, else: score
        score = if urgency == "normal", do: score + 10, else: score
        score = if category == "engineering", do: score + 20, else: score
        score = if category == "billing", do: score + 10, else: score
        score = if body_len > 200, do: score + 10, else: score

        priority =
          cond do
            score >= 50 -> "critical"
            score >= 20 -> "normal"
            true -> "low"
          end

        team =
          case category do
            "engineering" -> "eng-team"
            "billing" -> "billing-team"
            "retention" -> "retention-team"
            _ -> "general-support"
          end

        new_state = state
          |> Map.put("priority", priority)
          |> Map.put("score", score)
          |> Map.put("assigned_team", team)

        result = input
          |> Map.put("priority", priority)
          |> Map.put("score", score)
          |> Map.put("assigned_team", team)

        {result, new_state}
        """
      }),
      node("n4", "condition", {680, 250}, %{
        "name" => "Route by Priority",
        "expression" => ~S"""
        cond do
          input["priority"] == "critical" -> 0
          input["priority"] == "normal" -> 1
          true -> 2
        end
        """,
        "branch_labels" => %{
          "0" => "Critical",
          "1" => "Normal",
          "2" => "Low"
        }
      }),
      node("n5", "elixir_code", {900, 80}, %{
        "name" => "Format Critical",
        "code" => ~S"""
        new_state = Map.put(state, "status", "escalated")
        {input, new_state}
        """
      }),
      node("n6", "end", {1120, 80}, %{
        "name" => "End (Critical)",
        "response_schema" => [
          field("category", "string", true),
          field("priority", "string", true),
          field("assigned_team", "string", true),
          field("status", "string", true)
        ],
        "response_mapping" => [
          mapping("category"),
          mapping("priority"),
          mapping("assigned_team"),
          mapping("status")
        ]
      }),
      node("n7", "elixir_code", {900, 260}, %{
        "name" => "Format Normal",
        "code" => ~S"""
        new_state = Map.put(state, "status", "queued")
        {input, new_state}
        """
      }),
      node("n8", "end", {1120, 260}, %{
        "name" => "End (Normal)",
        "response_schema" => [
          field("category", "string", true),
          field("priority", "string", true),
          field("status", "string", true)
        ],
        "response_mapping" => [
          mapping("category"),
          mapping("priority"),
          mapping("status")
        ]
      }),
      node("n9", "elixir_code", {900, 440}, %{
        "name" => "Format Low",
        "code" => ~S"""
        new_state = Map.put(state, "status", "backlog")
        {input, new_state}
        """
      }),
      node("n10", "end", {1120, 440}, %{
        "name" => "End (Low)",
        "response_schema" => [
          field("category", "string", true),
          field("priority", "string", true),
          field("status", "string", true)
        ],
        "response_mapping" => [
          mapping("category"),
          mapping("priority"),
          mapping("status")
        ]
      })
    ]
  end
end
