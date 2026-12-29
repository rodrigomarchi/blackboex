defmodule Blackboex.Samples.FlowTemplates.LeadScoring do
  @moduledoc """
  Lead Scoring template — CRM lead qualification pipeline.

  Receives a lead (name, email, company, budget) and scores them for sales
  qualification. Demonstrates debug logging, skip conditions, and fail nodes.

  ## Flow graph

      Start → Debug: Log Lead → Score Lead (skippable) → Route by Score
        → Branch 0 (qualified): Enrich Lead → End Success
        → Branch 1 (unqualified): Fail
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the Lead Scoring flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "lead_scoring",
      name: "Lead Scoring",
      description:
        "CRM lead qualification with scoring, debug logging, and conditional rejection",
      category: "Advanced",
      icon: "hero-star",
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
          {"n4", 1, "n7"},
          {"n5", "n6"}
        ])
      )

  defp nodes do
    [
      # ── Start ──
      node("n1", "start", {50, 250}, %{
        "name" => "Start",
        "execution_mode" => "sync",
        "timeout" => 30_000,
        "payload_schema" => [
          field("name", "string", true, %{"min_length" => 1}),
          field("email", "string", false),
          field("company", "string", false),
          field("budget", "integer", false),
          field("skip_scoring", "boolean", false)
        ],
        "state_schema" => [
          variable("score", "integer", 0),
          variable("qualified", "boolean", false),
          variable("debug_lead", "string", nil)
        ]
      }),

      # ── Debug: Log Lead ──
      node("n2", "debug", {250, 250}, %{
        "name" => "Log Lead",
        "expression" =>
          ~S|%{"name" => input["name"], "email" => input["email"], "company" => input["company"], "budget" => input["budget"]}|,
        "log_level" => "info",
        "state_key" => "debug_lead"
      }),

      # ── Score Lead (with skip_condition) ──
      node("n3", "elixir_code", {450, 250}, %{
        "name" => "Score Lead",
        "skip_condition" => ~S|input["skip_scoring"] == true|,
        "code" => ~S"""
        score = 0
        score = if input["email"] != nil and input["email"] != "", do: score + 20, else: score
        score = if input["company"] != nil and input["company"] != "", do: score + 30, else: score
        score = if is_integer(input["budget"]) and input["budget"] > 1000, do: score + 50, else: score
        qualified = score >= 50

        result = %{"score" => score, "qualified" => qualified, "lead" => input}
        {result, Map.merge(state, %{"score" => score, "qualified" => qualified})}
        """
      }),

      # ── Route by Score ──
      node("n4", "condition", {650, 250}, %{
        "name" => "Route by Score",
        "expression" =>
          ~S|if input["qualified"] == true or input["qualified"] == nil, do: 0, else: 1|,
        "branch_labels" => %{"0" => "Qualified", "1" => "Not Qualified"}
      }),

      # ── Branch 0: Enrich Lead ──
      node("n5", "elixir_code", {900, 150}, %{
        "name" => "Enrich Lead",
        "code" => ~S"""
        lead = if is_map(input["lead"]), do: input["lead"], else: input
        result = %{
          "status" => "qualified",
          "name" => lead["name"],
          "email" => lead["email"],
          "company" => lead["company"],
          "score" => state["score"]
        }
        {result, Map.put(state, "enriched", true)}
        """
      }),

      # ── Branch 0: End Success ──
      node("n6", "end", {1150, 150}, %{"name" => "End Success"}),

      # ── Branch 1: Fail ──
      node("n7", "fail", {900, 400}, %{
        "name" => "Fail",
        "message" => ~S|"Lead not qualified: score #{state["score"]} is below threshold"|,
        "include_state" => false
      })
    ]
  end
end
