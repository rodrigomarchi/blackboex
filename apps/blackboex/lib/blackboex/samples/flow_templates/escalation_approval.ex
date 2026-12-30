defmodule Blackboex.Samples.FlowTemplates.EscalationApproval do
  @moduledoc """
  Escalation Approval template.

  Business operations approval flow. If the requested amount falls below a
  configured auto-approve threshold the flow is auto-approved immediately;
  otherwise it halts on a `webhook_wait` node until another system posts an
  approval_decision event. When a person of the project decides, use an `approval` node
  (see `ApprovalWorkflow`).

  ## Flow graph

      Start → Prepare Request → Check Auto-Approve (2-way)
        → 0 (needs approval): Wait → Process Decision (2-way)
             → 0: Approved → End (Approved)
             → 1: Rejected → End (Rejected)
        → 1 (auto): Auto Approve → End (Auto-Approved)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the Escalation Approval flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "escalation_approval",
      name: "Escalation Approval",
      description:
        "Approves small requests by itself and waits for another system to decide the larger ones, over a webhook",
      category: "Business Operations",
      icon: "hero-clock",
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
          {"n5", 1, "n8"},
          {"n8", "n9"},
          {"n3", 1, "n10"},
          {"n10", "n11"}
        ])
      )

  defp nodes do
    [
      node("n1", "start", {50, 300}, %{
        "name" => "Start",
        "execution_mode" => "sync",
        "timeout" => 30_000,
        "payload_schema" => [
          field("request", "string", true, %{"min_length" => 1}),
          field("amount", "integer", true),
          field("requester", "string", true, %{"min_length" => 1}),
          field("auto_approve_below", "integer", false)
        ],
        "state_schema" => [
          variable("decision", "string", "pending"),
          variable("reason", "string", ""),
          variable("approved_by", "string", ""),
          variable("escalation_level", "integer", 0),
          variable("auto_approved", "boolean", false)
        ]
      }),
      node("n2", "elixir_code", {260, 300}, %{
        "name" => "Prepare Request",
        "code" => ~S"""
        new_state = Map.put(state, "escalation_level", 1)
        {input, new_state}
        """
      }),
      node("n3", "condition", {470, 300}, %{
        "name" => "Check Auto-Approve",
        "expression" => ~S"""
        threshold = input["auto_approve_below"] || 0
        if input["amount"] >= threshold and threshold > 0, do: 0, else: 1
        """,
        "branch_labels" => %{
          "0" => "Needs Approval",
          "1" => "Auto Approve"
        }
      }),
      node("n4", "webhook_wait", {700, 120}, %{
        "name" => "Wait for Approval",
        "event_type" => "approval_decision",
        "timeout_ms" => 3_600_000
      }),
      node("n5", "condition", {920, 120}, %{
        "name" => "Process Decision",
        "expression" => ~S|if input["decision"] == "approved", do: 0, else: 1|,
        "branch_labels" => %{
          "0" => "Approved",
          "1" => "Rejected"
        }
      }),
      node("n6", "elixir_code", {1140, 40}, %{
        "name" => "Approved",
        "code" => ~S"""
        new_state = state
          |> Map.put("decision", "approved")
          |> Map.put("reason", input["reason"] || "Approved by reviewer")
          |> Map.put("approved_by", input["approved_by"] || "reviewer")
        {input, new_state}
        """
      }),
      node("n7", "end", {1360, 40}, %{
        "name" => "End (Approved)",
        "response_schema" => [
          field("decision", "string", true),
          field("reason", "string", false),
          field("approved_by", "string", false),
          field("escalation_level", "integer", false)
        ],
        "response_mapping" => [
          mapping("decision"),
          mapping("reason"),
          mapping("approved_by"),
          mapping("escalation_level")
        ]
      }),
      node("n8", "elixir_code", {1140, 220}, %{
        "name" => "Rejected",
        "code" => ~S"""
        new_state = state
          |> Map.put("decision", "rejected")
          |> Map.put("reason", input["reason"] || "Rejected by reviewer")
          |> Map.put("approved_by", input["approved_by"] || "reviewer")
        {input, new_state}
        """
      }),
      node("n9", "end", {1360, 220}, %{
        "name" => "End (Rejected)",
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
      node("n10", "elixir_code", {700, 480}, %{
        "name" => "Auto Approve",
        "code" => ~S"""
        new_state = state
          |> Map.put("decision", "auto_approved")
          |> Map.put("auto_approved", true)
          |> Map.put("approved_by", "system")
          |> Map.put("reason", "Amount #{input["amount"]} below auto-approve threshold")
        {input, new_state}
        """
      }),
      node("n11", "end", {920, 480}, %{
        "name" => "End (Auto-Approved)",
        "response_schema" => [
          field("decision", "string", true),
          field("auto_approved", "boolean", true),
          field("approved_by", "string", false),
          field("reason", "string", false)
        ],
        "response_mapping" => [
          mapping("decision"),
          mapping("auto_approved"),
          mapping("approved_by"),
          mapping("reason")
        ]
      })
    ]
  end
end
