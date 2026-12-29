defmodule Blackboex.Samples.FlowTemplates.ApprovalWorkflow do
  @moduledoc """
  Approval Workflow template.

  A flow that conditionally halts for human approval via webhook_wait,
  then processes the result. Tests halt/resume lifecycle and conditional
  skipping of the wait step.

  ## Flow graph

      Start (request: string, amount: integer, auto_approve_below: integer)
        → Evaluate Request (elixir_code — check if auto-approve)
        → Needs Approval? (condition: 2-way)
          → Port 0: Wait for Approval (webhook_wait) → Process Approval (elixir_code) → End (Approved)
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
        "Conditionally halts for human approval via webhook_wait — tests halt/resume lifecycle",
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
          {"n7", "n8"}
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

      # ── n4: Wait for Approval (webhook_wait) ──
      node("n4", "webhook_wait", {720, 100}, %{
        "name" => "Wait for Approval",
        "event_type" => "approval_decision",
        "timeout_ms" => 3_600_000
      }),

      # ── n5: Process Approval ──
      node("n5", "elixir_code", {960, 100}, %{
        "name" => "Process Approval",
        "code" => ~S"""
        decision = input["decision"] || "approved"
        reason = input["reason"] || ""
        approved_by = input["approved_by"] || "reviewer"

        new_state = state
          |> Map.put("decision", decision)
          |> Map.put("reason", reason)
          |> Map.put("approved_by", approved_by)

        {input, new_state}
        """
      }),

      # ── n6: End (Approved) ──
      node("n6", "end", {1200, 100}, %{
        "name" => "End (Approved)",
        "response_schema" => [
          field("decision", "string", true),
          field("reason", "string", false),
          field("approved_by", "string", false)
        ],
        "response_mapping" => [
          mapping("decision"),
          mapping("reason"),
          mapping("approved_by")
        ]
      }),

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
      node("n8", "end", {960, 400}, %{
        "name" => "End (Auto-Approved)",
        "response_schema" => [
          field("decision", "string", true),
          field("reason", "string", false),
          field("approved_by", "string", false)
        ],
        "response_mapping" => [
          mapping("decision"),
          mapping("reason"),
          mapping("approved_by")
        ]
      })
    ]
  end
end
