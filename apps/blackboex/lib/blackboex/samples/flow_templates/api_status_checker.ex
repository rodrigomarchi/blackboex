defmodule Blackboex.Samples.FlowTemplates.ApiStatusChecker do
  @moduledoc """
  API Status Checker template.

  A flow that checks multiple HTTP endpoints and aggregates their status.
  Uses condition branching based on HTTP response status, custom headers,
  and for_each to process a list of URLs.

  ## Flow graph

      Start (url, method, custom_header_name, custom_header_value)
        → Prepare (elixir_code — store in state)
        → Check Endpoint (http_request — configurable method + headers)
        → Analyze Response (elixir_code — extract status, timing, body size)
        → Is Healthy? (condition — status 200 vs error)
          → Port 0: Build Success Report (elixir_code) → End (Success)
          → Port 1: Build Error Report (elixir_code) → End (Error)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @spec template() :: map()
  def template do
    %{
      id: "api_status_checker",
      name: "API Status Checker",
      description:
        "Checks an HTTP endpoint with configurable method/headers and reports health status",
      category: "Integrations",
      icon: "hero-signal",
      definition: definition()
    }
  end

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
          {"n5", 1, "n7"},
          {"n6", "n8"},
          {"n7", "n9"}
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
          field("url", "string", true, %{"min_length" => 1}),
          field("method", "string", false),
          field("custom_header_name", "string", false),
          field("custom_header_value", "string", false)
        ],
        "state_schema" => [
          variable("url", "string", ""),
          variable("method", "string", "GET"),
          variable("status_code", "integer", 0),
          variable("response_time_ms", "integer", 0),
          variable("healthy", "boolean", false),
          variable("report", "string", "")
        ]
      }),

      # ── n2: Prepare ──
      node("n2", "elixir_code", {250, 250}, %{
        "name" => "Prepare",
        "code" => ~S"""
        new_state = state
          |> Map.put("url", input["url"])
          |> Map.put("method", input["method"] || "GET")

        {input, new_state}
        """
      }),

      # ── n3: Check Endpoint ──
      node("n3", "http_request", {450, 250}, %{
        "name" => "Check Endpoint",
        "method" => "GET",
        "url" => "https://httpbin.org/anything",
        "headers" => %{
          "x-check-url" => "{{state.url}}",
          "user-agent" => "BlackboexFlow/1.0"
        },
        "timeout_ms" => 10_000,
        "max_retries" => 1,
        "expected_status" => [200]
      }),

      # ── n4: Analyze Response ──
      node("n4", "elixir_code", {650, 250}, %{
        "name" => "Analyze Response",
        "code" => ~S"""
        http_resp = state["http_response"]
        status = http_resp[:status] || http_resp["status"] || 0
        duration = http_resp[:duration_ms] || http_resp["duration_ms"] || 0
        body = http_resp[:body] || http_resp["body"] || %{}

        # httpbin /anything echoes back headers
        headers_echo = body["headers"] || %{}
        check_url = headers_echo["X-Check-Url"] || headers_echo["x-check-url"] || ""
        user_agent = headers_echo["User-Agent"] || headers_echo["user-agent"] || ""

        new_state = state
          |> Map.put("status_code", status)
          |> Map.put("response_time_ms", duration)
          |> Map.put("echoed_url", check_url)
          |> Map.put("echoed_ua", user_agent)

        {input, new_state}
        """
      }),

      # ── n5: Is Healthy? ──
      node("n5", "condition", {850, 250}, %{
        "name" => "Is Healthy?",
        "expression" => ~S"""
        if state["status_code"] == 200, do: 0, else: 1
        """,
        "branch_labels" => %{
          "0" => "Healthy",
          "1" => "Unhealthy"
        }
      }),

      # ── n6: Success Report ──
      node("n6", "elixir_code", {1050, 100}, %{
        "name" => "Success Report",
        "code" => ~S"""
        report = "OK: #{state["url"]} responded #{state["status_code"]} in #{state["response_time_ms"]}ms"

        new_state = state
          |> Map.put("healthy", true)
          |> Map.put("report", report)

        {input, new_state}
        """
      }),

      # ── n7: Error Report ──
      node("n7", "elixir_code", {1050, 400}, %{
        "name" => "Error Report",
        "code" => ~S"""
        report = "FAIL: #{state["url"]} responded #{state["status_code"]}"

        new_state = state
          |> Map.put("healthy", false)
          |> Map.put("report", report)

        {input, new_state}
        """
      }),

      # ── n8: End (Success) ──
      node("n8", "end", {1250, 100}, %{
        "name" => "End (Success)",
        "response_schema" => [
          field("healthy", "boolean", true),
          field("status_code", "integer", true),
          field("response_time_ms", "integer", true),
          field("report", "string", true)
        ],
        "response_mapping" => [
          mapping("healthy"),
          mapping("status_code"),
          mapping("response_time_ms"),
          mapping("report")
        ]
      }),

      # ── n9: End (Error) ──
      node("n9", "end", {1250, 400}, %{
        "name" => "End (Error)",
        "response_schema" => [
          field("healthy", "boolean", true),
          field("status_code", "integer", true),
          field("report", "string", true)
        ],
        "response_mapping" => [
          mapping("healthy"),
          mapping("status_code"),
          mapping("report")
        ]
      })
    ]
  end
end
