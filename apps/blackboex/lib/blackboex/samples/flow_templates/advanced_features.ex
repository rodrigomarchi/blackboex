defmodule Blackboex.Samples.FlowTemplates.AdvancedFeatures do
  @moduledoc """
  Advanced Features template — Data Validation Pipeline.

  Demonstrates the new flow engine capabilities:
  - Debug node for input inspection
  - Skip condition on validation node
  - Fail node for explicit error signaling
  - Branching with condition

  ## Flow graph

      Start → Debug (log input) → Validate (skippable) → Route
        → Branch 0: Transform → End (Success)
        → Branch 1: Fail (validation error)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the Advanced Features flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "advanced_features",
      name: "Advanced Features",
      description:
        "Checks the data that arrives, skips what is not needed, and stops with a clear error",
      category: "Advanced",
      icon: "hero-beaker",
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
        "payload_schema" => [
          field("name", "string", true, %{"min_length" => 1}),
          field("email", "string", false),
          field("strict_mode", "boolean", false),
          field("skip_validation", "boolean", false)
        ],
        "state_schema" => [
          variable("validated", "boolean", false),
          variable("debug_input", "string", nil)
        ]
      }),

      # ── Debug: Log Input ──
      node("n2", "debug", {250, 250}, %{
        "name" => "Log Input",
        "expression" =>
          ~S|%{"name" => input["name"], "email" => input["email"], "strict" => input["strict_mode"]}|,
        "log_level" => "info",
        "state_key" => "debug_input"
      }),

      # ── Validate Data (with skip_condition) ──
      node("n3", "elixir_code", {450, 250}, %{
        "name" => "Validate Data",
        "skip_condition" => ~S|input["skip_validation"] == true|,
        "code" => ~S"""
        name = input["name"]
        email = input["email"]
        strict = input["strict_mode"]

        errors = []
        errors = if is_nil(name) or name == "", do: ["name is required" | errors], else: errors
        errors = if strict == true and (is_nil(email) or email == ""), do: ["email required in strict mode" | errors], else: errors

        valid? = errors == []

        result = %{
          "valid" => valid?,
          "errors" => Enum.reverse(errors),
          "data" => input
        }

        {result, Map.put(state, "validated", valid?)}
        """
      }),

      # ── Route by Validity ──
      node("n4", "condition", {650, 250}, %{
        "name" => "Route by Validity",
        "expression" => ~S|if input["valid"] == true or input["valid"] == nil, do: 0, else: 1|,
        "branch_labels" => %{"0" => "Valid", "1" => "Invalid"}
      }),

      # ── Branch 0: Transform Data ──
      node("n5", "elixir_code", {900, 150}, %{
        "name" => "Transform Data",
        "code" => ~S"""
        data = if is_map(input["data"]), do: input["data"], else: input
        name = data["name"] || ""

        result = %{
          "greeting" => "Hello, #{String.upcase(name)}!",
          "processed" => true,
          "email" => data["email"]
        }

        {result, Map.put(state, "transformed", true)}
        """
      }),

      # ── Branch 0: End (Success) ──
      node("n6", "end", {1150, 150}, %{"name" => "End (Success)"}),

      # ── Branch 1: Fail ──
      node("n7", "fail", {900, 400}, %{
        "name" => "Validation Failed",
        "message" => ~S|"Validation failed: #{Enum.join(input["errors"], ", ")}"|,
        "include_state" => false
      })
    ]
  end
end
