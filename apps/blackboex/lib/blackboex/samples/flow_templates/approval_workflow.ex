defmodule Blackboex.Samples.FlowTemplates.ApprovalWorkflow do
  @moduledoc """
  Approval Workflow template.

  Small requests are approved by themselves. The others wait for a person, on the Approvals
  page of the project.

  ## Flow graph

      Start (request: string, amount: integer, auto_approve_below: integer)
        → Evaluate Request (elixir_code — check if auto-approve)
        → Needs Approval? (condition: 2-way)
          → Port 0: Ask a Person (approval)
              → Port 0: Record Approval (elixir_code) → End (Approved)
              → Port 1: Record Rejection (elixir_code) → End (Rejected)
          → Port 1: Auto Approve (elixir_code) → End (Auto-Approved)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the Approval Workflow flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "approval_workflow",
      name: "Approval Workflow",
      description:
        "Approves small requests by itself and asks a person about the others, on the Approvals page",
      category: "Advanced",
      icon: "hero-shield-check",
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
          {"n4", "n5"},
          {"n5", "n6"},
          {"n3", 1, "n7"},
          {"n7", "n8"},
          {"n4", 1, "n9"},
          {"n9", "n10"}
        ])
      )

  defp nodes do
    [
      # ── n1: Start ──
      node("n1", "start", {50, 250}, %{
        "name" => "Start",
        "execution_mode" => "sync",
        "timeout" => 30_000,
        "payload_schema" => [
          field("request", "string", true, %{"min_length" => 1}),
          field("amount", "integer", true),
          field("auto_approve_below", "integer", false)
        ],
        "state_schema" => [
          variable("decision", "string", "pending"),
          variable("reason", "string", ""),
          variable("approved_by", "string", "")
        ]
      }),

      # ── n2: Evaluate Request ──
      node("n2", "elixir_code", {280, 250}, %{
        "name" => "Evaluate Request",
        "code" => ~S"""
        {input, state}
        """
      }),

      # ── n3: Needs Approval? ──
      node("n3", "condition", {480, 250}, %{
        "name" => "Needs Approval?",
        "expression" => ~S"""
        threshold = input["auto_approve_below"] || 0
        if input["amount"] >= threshold and threshold > 0, do: 0, else: 1
        """,
        "branch_labels" => %{
          "0" => "Needs Approval",
          "1" => "Auto Approve"
        }
      }),

      # ── n4: Ask a Person ──
      node("n4", "approval", {720, 100}, %{
        "name" => "Ask a Person",
        "title" => "{{input.request}}: {{input.amount}}",
        "message" => "The amount is over the limit that is approved without a person.",
        "expires_in_hours" => 72
      }),

      # ── n5, n6: Approved ──
      node("n5", "elixir_code", {960, 20}, record("Record Approval")),
      node("n6", "end", {1200, 20}, answer("End (Approved)")),

      # ── n9, n10: Rejected, or nobody decided in 72 hours ──
      node("n9", "elixir_code", {960, 200}, record("Record Rejection")),
      node("n10", "end", {1200, 200}, answer("End (Rejected)")),

      # ── n7: Auto Approve ──
      node("n7", "elixir_code", {720, 400}, %{
        "name" => "Auto Approve",
        "code" => ~S"""
        new_state = state
          |> Map.put("decision", "auto_approved")
          |> Map.put("reason", "Amount #{input["amount"]} below threshold")
          |> Map.put("approved_by", "system")

        {input, new_state}
        """
      }),

      # ── n8: End (Auto-Approved) ──
      node("n8", "end", {960, 400}, answer("End (Auto-Approved)"))
    ]
  end

  defp record(name) do
    %{
      "name" => name,
      "code" => ~S"""
      approval = state["approval"]

      new_state = state
        |> Map.put("decision", approval["status"])
        |> Map.put("reason", approval["note"] || "")
        |> Map.put("approved_by", approval["decided_by"] || "")

      {input, new_state}
      """
    }
  end

  defp answer(name) do
    %{
      "name" => name,
      "response_schema" => [
        field("decision", "string", true),
        field("reason", "string", false),
        field("approved_by", "string", false)
      ],
      "response_mapping" => [mapping("decision"), mapping("reason"), mapping("approved_by")]
    }
  end
end
