defmodule Blackboex.Samples.FlowTemplates.GithubCiResponder do
  @moduledoc """
  GitHub CI/CD Event Responder template.

  Listens to CI/CD webhook events (build_failed, pr_merged, deployment_success,
  pr_opened) and routes them to appropriate actions: creates a ticket for
  failures, notifies Slack for merges, triggers downstream deploys for
  successes, and acknowledges PR opens. Uses httpbin.org to simulate API calls.

  ## Flow graph

      Start (event_type, repository, branch, actor, ...)
        → Debug: Log CI Event
        → Validate Event (elixir_code)
        → Route CI Event (condition: 4-way)
          → Port 0 (build_failed):       Prepare Ticket → Create Ticket API → Record Failure → End (Build Failed)
          → Port 1 (pr_merged):          Format Merge → Notify Slack → Record Merge → End (PR Merged)
          → Port 2 (deployment_success): Prepare Deploy → Trigger Deploy → End (Deployment Success)
          → Port 3 (pr_opened):          Acknowledge PR → End (PR Opened)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the GitHub CI Responder flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "github_ci_responder",
      name: "GitHub CI Responder",
      description:
        "Routes CI/CD webhook events to ticket creation, Slack notifications, or deploy triggers",
      category: "DevOps & Monitoring",
      icon: "hero-code-bracket",
      definition: definition()
    }
  end

  @doc false
  @spec definition() :: map()
  def definition, do: definition(nodes(), edges(connections()))

  defp nodes do
    [
      # ── n1: Start ──
      node("n1", "start", {50, 250}, %{
        "name" => "Start",
        "execution_mode" => "sync",
        "timeout" => 30_000,
        "payload_schema" => [
          field("event_type", "string", true, %{"min_length" => 1}),
          field("repository", "string", true, %{"min_length" => 1}),
          field("branch", "string", true, %{"min_length" => 1}),
          field("actor", "string", true, %{"min_length" => 1}),
          field("commit_sha", "string", false),
          field("build_url", "string", false),
          field("pr_number", "integer", false)
        ],
        "state_schema" => [
          variable("action_taken", "string", ""),
          variable("ticket_id", "string", ""),
          variable("notification_sent", "boolean", false),
          variable("deploy_triggered", "boolean", false),
          variable("debug_event", "string", nil)
        ]
      }),

      # ── n2: Debug: Log CI Event ──
      node("n2", "debug", {270, 250}, %{
        "name" => "Debug: Log CI Event",
        "expression" =>
          ~S|%{"event" => input["event_type"], "repo" => input["repository"], "branch" => input["branch"], "actor" => input["actor"]}|,
        "log_level" => "info",
        "state_key" => "debug_event"
      }),

      # ── n3: Validate Event ──
      node("n3", "elixir_code", {490, 250}, %{
        "name" => "Validate Event",
        "code" => ~S"""
        summary = "#{input["event_type"]} on #{input["repository"]}@#{input["branch"]} by #{input["actor"]}"
        result = Map.put(input, "summary", summary)
        {result, state}
        """
      }),

      # ── n4: Route CI Event (4-way condition) ──
      node("n4", "condition", {710, 250}, %{
        "name" => "Route CI Event",
        "expression" => ~S"""
        case input["event_type"] do
          "build_failed" -> 0
          "pr_merged" -> 1
          "deployment_success" -> 2
          _ -> 3
        end
        """,
        "branch_labels" => %{
          "0" => "Build Failed",
          "1" => "PR Merged",
          "2" => "Deployment",
          "3" => "PR Opened"
        }
      }),

      # ── n5: Prepare Failure Ticket ──
      node("n5", "elixir_code", {960, 50}, %{
        "name" => "Prepare Failure Ticket",
        "code" => ~S"""
        ticket_id = "BUG-" <> (Ecto.UUID.generate() |> String.slice(0, 8))
        new_state = Map.put(state, "ticket_id", ticket_id)
        {input, new_state}
        """
      }),

      # ── n6: Create Failure Ticket ──
      node("n6", "http_request", {1160, 50}, %{
        "name" => "Create Failure Ticket",
        "method" => "POST",
        "url" => "https://httpbin.org/post",
        "headers" => %{"content-type" => "application/json"},
        "body_template" =>
          ~S|{"ticket_id": "{{state.ticket_id}}", "title": "Build failed: {{input.repository}}@{{input.branch}}", "build_url": "{{input.build_url}}"}|,
        "timeout_ms" => 10_000,
        "max_retries" => 1,
        "expected_status" => [200]
      }),

      # ── n7: Record Failure ──
      node("n7", "elixir_code", {1360, 50}, %{
        "name" => "Record Failure",
        "code" => ~S"""
        new_state =
          state
          |> Map.put("action_taken", "ticket_created")
          |> Map.put("notification_sent", true)
        {input, new_state}
        """
      }),

      # ── n8: End (Build Failed) ──
      node("n8", "end", {1560, 50}, %{
        "name" => "End (Build Failed)",
        "response_schema" => [
          field("action_taken", "string", true),
          field("ticket_id", "string", false),
          field("notification_sent", "boolean", true)
        ],
        "response_mapping" => [
          mapping("action_taken"),
          mapping("ticket_id"),
          mapping("notification_sent")
        ]
      }),

      # ── n9: Format Merge Notification ──
      node("n9", "elixir_code", {960, 200}, %{
        "name" => "Format Merge Notification",
        "code" => ~S"""
        new_state = Map.put(state, "action_taken", "merge_notified")
        {input, new_state}
        """
      }),

      # ── n10: Notify Merge to Slack ──
      node("n10", "http_request", {1160, 200}, %{
        "name" => "Notify Merge to Slack",
        "method" => "POST",
        "url" => "https://httpbin.org/post",
        "headers" => %{"content-type" => "application/json"},
        "body_template" =>
          ~S|{"channel": "#deploys", "text": "PR #{{input.pr_number}} merged into {{input.repository}}@{{input.branch}} by {{input.actor}}"}|,
        "timeout_ms" => 10_000,
        "max_retries" => 1,
        "expected_status" => [200]
      }),

      # ── n11: Record Merge ──
      node("n11", "elixir_code", {1360, 200}, %{
        "name" => "Record Merge",
        "code" => ~S"""
        {input, Map.put(state, "notification_sent", true)}
        """
      }),

      # ── n12: End (PR Merged) ──
      node("n12", "end", {1560, 200}, %{
        "name" => "End (PR Merged)",
        "response_schema" => [
          field("action_taken", "string", true),
          field("notification_sent", "boolean", true)
        ],
        "response_mapping" => [
          mapping("action_taken"),
          mapping("notification_sent")
        ]
      }),

      # ── n13: Prepare Deploy Trigger ──
      node("n13", "elixir_code", {960, 350}, %{
        "name" => "Prepare Deploy Trigger",
        "code" => ~S"""
        new_state =
          state
          |> Map.put("action_taken", "deploy_triggered")
          |> Map.put("deploy_triggered", true)
        {input, new_state}
        """
      }),

      # ── n14: Trigger Downstream Deploy ──
      node("n14", "http_request", {1160, 350}, %{
        "name" => "Trigger Downstream Deploy",
        "method" => "POST",
        "url" => "https://httpbin.org/post",
        "headers" => %{"content-type" => "application/json"},
        "body_template" =>
          ~S|{"trigger": "deploy", "repository": "{{input.repository}}", "branch": "{{input.branch}}", "sha": "{{input.commit_sha}}"}|,
        "timeout_ms" => 10_000,
        "max_retries" => 1,
        "expected_status" => [200]
      }),

      # ── n15: End (Deployment Success) ──
      node("n15", "end", {1360, 350}, %{
        "name" => "End (Deployment Success)",
        "response_schema" => [
          field("action_taken", "string", true),
          field("deploy_triggered", "boolean", true)
        ],
        "response_mapping" => [
          mapping("action_taken"),
          mapping("deploy_triggered")
        ]
      }),

      # ── n16: Acknowledge PR ──
      node("n16", "elixir_code", {960, 500}, %{
        "name" => "Acknowledge PR",
        "code" => ~S"""
        new_state =
          state
          |> Map.put("action_taken", "pr_acknowledged")
          |> Map.put("notification_sent", true)
        {input, new_state}
        """
      }),

      # ── n17: End (PR Opened) ──
      node("n17", "end", {1160, 500}, %{
        "name" => "End (PR Opened)",
        "response_schema" => [
          field("action_taken", "string", true),
          field("notification_sent", "boolean", true)
        ],
        "response_mapping" => [
          mapping("action_taken"),
          mapping("notification_sent")
        ]
      })
    ]
  end

  defp connections do
    [
      {"n1", "n2"},
      {"n2", "n3"},
      {"n3", "n4"},
      # Build failed branch
      {"n4", "n5"},
      {"n5", "n6"},
      {"n6", "n7"},
      {"n7", "n8"},
      # PR merged branch
      {"n4", 1, "n9"},
      {"n9", "n10"},
      {"n10", "n11"},
      {"n11", "n12"},
      # Deployment success branch
      {"n4", 2, "n13"},
      {"n13", "n14"},
      {"n14", "n15"},
      # PR opened branch
      {"n4", 3, "n16"},
      {"n16", "n17"}
    ]
  end
end
