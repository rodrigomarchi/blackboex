defmodule Blackboex.Samples.FlowTemplates.ApprovalWithTimeout do
  @moduledoc """
  Human Approval with Timeout + Reminder template.

  Sends an approval request, waits for a human response via webhook_wait.
  If no response, sends a reminder and waits again. If still no response,
  auto-escalates. Demonstrates the "Human in the Loop with Timeout" pattern
  — Temporal's canonical durable workflow example.

  ## Flow graph

      Start (request_title, requester, amount, approver_email, simulate_timeout?)
        → Prepare Request (elixir_code)
        → Send Approval Request (http_request → httpbin)
        → Skip Wait? (condition: test bypass via simulate_timeout)
          → Port 0 (normal):
              Wait for Decision (webhook_wait, 60 min)
              → Decision Received? (condition)
                → Port 0: Process Decision → End (Decided)
                → Port 1: Send Reminder → Send Reminder Notification
                    → Wait After Reminder (webhook_wait, 30 min)
                    → Decision After Reminder? (condition)
                      → Port 0: Process Final Decision → End (Decided After Reminder)
                      → Port 1: Auto-Escalate → End (Escalated)
          → Port 1 (test): Process Timeout → End (Test Timeout)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the Human Approval with Timeout flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "approval_with_timeout",
      name: "Human Approval with Timeout + Reminder",
      description:
        "Halts for human approval, sends a reminder after timeout, auto-escalates if still no response",
      category: "Business Operations",
      icon: "hero-clock",
      definition: definition()
    }
  end

  @doc false
  @spec definition() :: map()
  def definition, do: definition(nodes(), edges(connections()))

  defp nodes do
    [
      # ── n1: Start ──
      node("n1", "start", {50, 300}, %{
        "name" => "Start",
        "execution_mode" => "sync",
        "timeout" => 30_000,
        "payload_schema" => [
          field("request_title", "string", true, %{"min_length" => 1}),
          field("requester", "string", true),
          field("amount", "integer", true),
          field("approver_email", "string", true),
          field("simulate_timeout", "boolean", false)
        ],
        "state_schema" => [
          variable("simulate_timeout", "boolean", false),
          variable("decision", "string", "pending"),
          variable("reminder_sent", "boolean", false),
          variable("escalated", "boolean", false),
          variable("approved_by", "string", ""),
          variable("request_url", "string", "")
        ]
      }),

      # ── n2: Prepare Request ──
      node("n2", "elixir_code", {270, 300}, %{
        "name" => "Prepare Request",
        "code" => ~S"""
        token = :crypto.strong_rand_bytes(8) |> Base.url_encode64(padding: false)
        request_url = "https://app.example.com/approvals/#{token}"

        new_state =
          state
          |> Map.merge(Map.take(input, ["request_title", "approver_email"]))
          |> Map.put("request_url", request_url)
          |> Map.put("simulate_timeout", input["simulate_timeout"] == true)

        {input, new_state}
        """
      }),

      # ── n3: Send Approval Request ──
      node("n3", "http_request", {490, 300}, %{
        "name" => "Send Approval Request",
        "method" => "POST",
        "url" => "https://httpbin.org/post",
        "headers" => %{"content-type" => "application/json"},
        "body_template" =>
          ~S|{"to": "{{input.approver_email}}", "subject": "Approval Required: {{input.request_title}}", "requester": "{{input.requester}}", "amount": {{input.amount}}, "approve_url": "{{state.request_url}}"}|,
        "timeout_ms" => 10_000,
        "max_retries" => 1,
        "expected_status" => [200]
      }),

      # ── n4: Skip Wait (Test Mode)? ──
      node("n4", "condition", {710, 300}, %{
        "name" => "Skip Wait (Test Mode)?",
        "expression" => ~S"""
        if state["simulate_timeout"] == true, do: 1, else: 0
        """,
        "branch_labels" => %{"0" => "Normal Flow", "1" => "Simulate Timeout"}
      }),

      # ── n5: Wait for Decision (Primary) ──
      node("n5", "webhook_wait", {930, 150}, %{
        "name" => "Wait for Decision (Primary)",
        "event_type" => "approval_response",
        "timeout_ms" => 3_600_000
      }),

      # ── n6: Decision Received? ──
      node("n6", "condition", {1150, 150}, %{
        "name" => "Decision Received?",
        "expression" => ~S"""
        if input["approved"] != nil, do: 0, else: 1
        """,
        "branch_labels" => %{"0" => "Approved/Rejected", "1" => "Timed Out"}
      }),

      # ── n7: Process Decision ──
      node("n7", "elixir_code", {1370, 50}, %{
        "name" => "Process Decision",
        "code" => ~S"""
        decision = if input["approved"] == true, do: "approved", else: "rejected"
        approved_by = input["approver"] || state["approver_email"]

        new_state =
          state
          |> Map.put("decision", decision)
          |> Map.put("approved_by", approved_by)

        {input, new_state}
        """
      }),

      # ── n8: End (Decided) ──
      node("n8", "end", {1570, 50}, %{
        "name" => "End (Decided)",
        "response_schema" => [
          field("decision", "string", true),
          field("approved_by", "string", true),
          field("reminder_sent", "boolean", true),
          field("escalated", "boolean", true)
        ],
        "response_mapping" => [
          mapping("decision"),
          mapping("approved_by"),
          mapping("reminder_sent"),
          mapping("escalated")
        ]
      }),

      # ── n9: Send Reminder ──
      node("n9", "elixir_code", {1370, 200}, %{
        "name" => "Send Reminder",
        "code" => ~S"""
        {input, Map.put(state, "reminder_sent", true)}
        """
      }),

      # ── n10: Send Reminder Notification ──
      node("n10", "http_request", {1570, 200}, %{
        "name" => "Send Reminder Notification",
        "method" => "POST",
        "url" => "https://httpbin.org/post",
        "headers" => %{"content-type" => "application/json"},
        "body_template" =>
          ~S|{"to": "{{state.approver_email}}", "subject": "REMINDER: {{state.request_title}} needs your approval", "reminder": true}|,
        "timeout_ms" => 10_000,
        "max_retries" => 1,
        "expected_status" => [200]
      }),

      # ── n11: Wait for Decision (After Reminder) ──
      node("n11", "webhook_wait", {1770, 200}, %{
        "name" => "Wait for Decision (After Reminder)",
        "event_type" => "approval_response",
        "timeout_ms" => 1_800_000
      }),

      # ── n12: Decision After Reminder? ──
      node("n12", "condition", {1970, 200}, %{
        "name" => "Decision After Reminder?",
        "expression" => ~S"""
        if input["approved"] != nil, do: 0, else: 1
        """,
        "branch_labels" => %{"0" => "Approved/Rejected", "1" => "Still No Response"}
      }),

      # ── n13: Process Final Decision ──
      node("n13", "elixir_code", {2170, 150}, %{
        "name" => "Process Final Decision",
        "code" => ~S"""
        decision = if input["approved"] == true, do: "approved", else: "rejected"
        approved_by = input["approver"] || state["approver_email"]

        new_state =
          state
          |> Map.put("decision", decision)
          |> Map.put("approved_by", approved_by)

        {input, new_state}
        """
      }),

      # ── n14: End (Decided After Reminder) ──
      node("n14", "end", {2370, 150}, %{
        "name" => "End (Decided After Reminder)",
        "response_schema" => [
          field("decision", "string", true),
          field("approved_by", "string", true),
          field("reminder_sent", "boolean", true),
          field("escalated", "boolean", true)
        ],
        "response_mapping" => [
          mapping("decision"),
          mapping("approved_by"),
          mapping("reminder_sent"),
          mapping("escalated")
        ]
      }),

      # ── n15: Auto-Escalate ──
      node("n15", "elixir_code", {2170, 300}, %{
        "name" => "Auto-Escalate",
        "code" => ~S"""
        new_state =
          state
          |> Map.put("decision", "escalated")
          |> Map.put("escalated", true)

        {input, new_state}
        """
      }),

      # ── n16: End (Escalated) ──
      node("n16", "end", {2370, 300}, %{
        "name" => "End (Escalated)",
        "response_schema" => [
          field("decision", "string", true),
          field("escalated", "boolean", true),
          field("reminder_sent", "boolean", true)
        ],
        "response_mapping" => [
          mapping("decision"),
          mapping("escalated"),
          mapping("reminder_sent")
        ]
      }),

      # ── n17: Process Timeout (Test) ──
      node("n17", "elixir_code", {930, 450}, %{
        "name" => "Process Timeout (Test)",
        "code" => ~S"""
        new_state =
          state
          |> Map.put("decision", "escalated")
          |> Map.put("escalated", true)

        {input, new_state}
        """
      }),

      # ── n18: End (Test Timeout) ──
      node("n18", "end", {1150, 450}, %{
        "name" => "End (Test Timeout)",
        "response_schema" => [
          field("decision", "string", true),
          field("escalated", "boolean", true),
          field("reminder_sent", "boolean", true)
        ],
        "response_mapping" => [
          mapping("decision"),
          mapping("escalated"),
          mapping("reminder_sent")
        ]
      })
    ]
  end

  defp connections do
    [
      {"n1", "n2"},
      {"n2", "n3"},
      {"n3", "n4"},
      # Normal path → webhook_wait
      {"n4", "n5"},
      {"n5", "n6"},
      # Decision received → process
      {"n6", "n7"},
      {"n7", "n8"},
      # Timed out → reminder
      {"n6", 1, "n9"},
      {"n9", "n10"},
      {"n10", "n11"},
      {"n11", "n12"},
      # After reminder: decision received
      {"n12", "n13"},
      {"n13", "n14"},
      # After reminder: still no response → escalate
      {"n12", 1, "n15"},
      {"n15", "n16"},
      # Test bypass → simulate timeout
      {"n4", 1, "n17"},
      {"n17", "n18"}
    ]
  end
end
