defmodule Blackboex.Samples.FlowTemplates.LlmRouter do
  @moduledoc """
  LLM Router / Model Dispatch template.

  Routes incoming prompts to different LLM API endpoints based on task type
  and budget tier. Demonstrates cost-optimized AI request routing — the #1
  n8n AI automation pattern in 2025. Uses httpbin.org to simulate LLM calls.

  ## Flow graph

      Start (prompt, task_type, budget_tier?)
        → Classify & Estimate (elixir_code — compute model_tier + token estimate)
        → Debug: Log Routing
        → Select Model (condition: 3-way)
          → Port 0 (high):     Prepare High → Call LLM → Extract → End (High Tier)
          → Port 1 (standard): Prepare Std  → Call LLM → Extract → End (Standard Tier)
          → Port 2 (low):      Prepare Low  → Call LLM → Extract → End (Low Tier)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the LLM Router flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "llm_router",
      name: "LLM Router",
      description:
        "Routes prompts to different AI model tiers based on task type and budget — cost-optimized dispatch",
      category: "AI & LLM",
      icon: "hero-cpu-chip",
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
          field("prompt", "string", true, %{"min_length" => 1}),
          field("task_type", "string", true),
          field("budget_tier", "string", false)
        ],
        "state_schema" => [
          variable("model_selected", "string", ""),
          variable("model_tier", "string", ""),
          variable("tokens_estimated", "integer", 0),
          variable("response", "string", ""),
          variable("debug_routing", "string", nil)
        ]
      }),

      # ── n2: Classify & Estimate ──
      node("n2", "elixir_code", {270, 250}, %{
        "name" => "Classify & Estimate",
        "code" => ~S"""
        budget = input["budget_tier"] || "standard"
        task = input["task_type"]
        tokens = div(byte_size(input["prompt"]), 4) + 10

        tier =
          cond do
            budget == "high" or task == "analysis" -> "high"
            budget == "low" or task == "classification" -> "low"
            true -> "standard"
          end

        new_state =
          state
          |> Map.put("prompt", input["prompt"])
          |> Map.put("model_tier", tier)
          |> Map.put("tokens_estimated", tokens)

        {input, new_state}
        """
      }),

      # ── n3: Debug: Log Routing ──
      node("n3", "debug", {490, 250}, %{
        "name" => "Debug: Log Routing",
        "expression" =>
          ~S|%{"task" => input["task_type"], "budget" => input["budget_tier"], "tier" => state["model_tier"], "tokens" => state["tokens_estimated"]}|,
        "log_level" => "info",
        "state_key" => "debug_routing"
      }),

      # ── n4: Select Model (3-way condition) ──
      node("n4", "condition", {710, 250}, %{
        "name" => "Select Model",
        "expression" => ~S"""
        case state["model_tier"] do
          "high" -> 0
          "low" -> 2
          _ -> 1
        end
        """,
        "branch_labels" => %{
          "0" => "High Tier",
          "1" => "Standard",
          "2" => "Low Tier"
        }
      }),

      # ── n5: Prepare High-Tier Request ──
      node("n5", "elixir_code", {960, 50}, %{
        "name" => "Prepare High-Tier Request",
        "code" => ~S"""
        {input, Map.put(state, "model_selected", "claude-opus-4-6")}
        """
      }),

      # ── n6: Call High-Tier LLM ──
      node("n6", "http_request", {1160, 50}, %{
        "name" => "Call High-Tier LLM",
        "method" => "POST",
        "url" => "https://httpbin.org/post",
        "headers" => %{"content-type" => "application/json"},
        "body_template" =>
          ~S|{"model": "{{state.model_selected}}", "task": "{{input.task_type}}", "prompt": "{{input.prompt}}"}|,
        "timeout_ms" => 30_000,
        "max_retries" => 2,
        "expected_status" => [200]
      }),

      # ── n7: Extract Response (High) ──
      node("n7", "elixir_code", {1360, 50}, %{
        "name" => "Extract Response (High)",
        "code" => ~S"""
        model = state["model_selected"]
        prompt = state["prompt"]
        response = "[#{model} high-tier response for: #{prompt}]"
        {input, Map.put(state, "response", response)}
        """
      }),

      # ── n8: End (High Tier) ──
      node("n8", "end", {1560, 50}, %{
        "name" => "End (High Tier)",
        "response_schema" => [
          field("model_selected", "string", true),
          field("model_tier", "string", true),
          field("tokens_estimated", "integer", true),
          field("response", "string", true)
        ],
        "response_mapping" => [
          mapping("model_selected"),
          mapping("model_tier"),
          mapping("tokens_estimated"),
          mapping("response")
        ]
      }),

      # ── n9: Prepare Standard Request ──
      node("n9", "elixir_code", {960, 250}, %{
        "name" => "Prepare Standard Request",
        "code" => ~S"""
        {input, Map.put(state, "model_selected", "claude-sonnet-4-6")}
        """
      }),

      # ── n10: Call Standard LLM ──
      node("n10", "http_request", {1160, 250}, %{
        "name" => "Call Standard LLM",
        "method" => "POST",
        "url" => "https://httpbin.org/post",
        "headers" => %{"content-type" => "application/json"},
        "body_template" =>
          ~S|{"model": "{{state.model_selected}}", "task": "{{input.task_type}}", "prompt": "{{input.prompt}}"}|,
        "timeout_ms" => 20_000,
        "max_retries" => 1,
        "expected_status" => [200]
      }),

      # ── n11: Extract Response (Standard) ──
      node("n11", "elixir_code", {1360, 250}, %{
        "name" => "Extract Response (Standard)",
        "code" => ~S"""
        model = state["model_selected"]
        prompt = state["prompt"]
        response = "[#{model} standard response for: #{prompt}]"
        {input, Map.put(state, "response", response)}
        """
      }),

      # ── n12: End (Standard Tier) ──
      node("n12", "end", {1560, 250}, %{
        "name" => "End (Standard Tier)",
        "response_schema" => [
          field("model_selected", "string", true),
          field("model_tier", "string", true),
          field("tokens_estimated", "integer", true),
          field("response", "string", true)
        ],
        "response_mapping" => [
          mapping("model_selected"),
          mapping("model_tier"),
          mapping("tokens_estimated"),
          mapping("response")
        ]
      }),

      # ── n13: Prepare Low-Tier Request ──
      node("n13", "elixir_code", {960, 450}, %{
        "name" => "Prepare Low-Tier Request",
        "code" => ~S"""
        {input, Map.put(state, "model_selected", "claude-haiku-4-5")}
        """
      }),

      # ── n14: Call Low-Tier LLM ──
      node("n14", "http_request", {1160, 450}, %{
        "name" => "Call Low-Tier LLM",
        "method" => "POST",
        "url" => "https://httpbin.org/post",
        "headers" => %{"content-type" => "application/json"},
        "body_template" =>
          ~S|{"model": "{{state.model_selected}}", "task": "{{input.task_type}}", "prompt": "{{input.prompt}}"}|,
        "timeout_ms" => 10_000,
        "max_retries" => 0,
        "expected_status" => [200]
      }),

      # ── n15: Extract Response (Low) ──
      node("n15", "elixir_code", {1360, 450}, %{
        "name" => "Extract Response (Low)",
        "code" => ~S"""
        model = state["model_selected"]
        prompt = state["prompt"]
        response = "[#{model} low-tier response for: #{prompt}]"
        {input, Map.put(state, "response", response)}
        """
      }),

      # ── n16: End (Low Tier) ──
      node("n16", "end", {1560, 450}, %{
        "name" => "End (Low Tier)",
        "response_schema" => [
          field("model_selected", "string", true),
          field("model_tier", "string", true),
          field("tokens_estimated", "integer", true),
          field("response", "string", true)
        ],
        "response_mapping" => [
          mapping("model_selected"),
          mapping("model_tier"),
          mapping("tokens_estimated"),
          mapping("response")
        ]
      })
    ]
  end

  defp connections do
    [
      {"n1", "n2"},
      {"n2", "n3"},
      {"n3", "n4"},
      # High tier branch
      {"n4", "n5"},
      {"n5", "n6"},
      {"n6", "n7"},
      {"n7", "n8"},
      # Standard branch
      {"n4", 1, "n9"},
      {"n9", "n10"},
      {"n10", "n11"},
      {"n11", "n12"},
      # Low tier branch
      {"n4", 2, "n13"},
      {"n13", "n14"},
      {"n14", "n15"},
      {"n15", "n16"}
    ]
  end
end
