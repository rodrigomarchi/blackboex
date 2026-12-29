defmodule Blackboex.Samples.FlowTemplates.CustomerOnboarding do
  @moduledoc """
  Customer Onboarding template.

  Customer Success pipeline: provisions an account, sends a welcome message,
  waits a day, then branches on whether the customer has become active. Active
  customers complete; inactive customers receive a nudge.

  ## Flow graph

      Start → Provision → Welcome → Wait Day 1 → Check Activity → Is Active?
        → 0: Complete Onboarding → End (Active)
        → 1: Send Nudge          → End (Nudged)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the Customer Onboarding flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "customer_onboarding",
      name: "Customer Onboarding",
      description: "Provisions, welcomes, and nudges new customers through a day-1 onboarding",
      category: "Customer Success",
      icon: "hero-user-plus",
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
          {"n7", "n8"},
          {"n6", 1, "n9"},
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
          field("customer_name", "string", true, %{"min_length" => 1}),
          field("email", "string", true, %{"min_length" => 1}),
          field("plan", "string", true, %{"min_length" => 1}),
          field("already_active", "boolean", false)
        ],
        "state_schema" => [
          variable("account_provisioned", "boolean", false),
          variable("welcome_sent", "boolean", false),
          variable("is_active", "boolean", false),
          variable("onboarding_step", "string", "start"),
          variable("nudge_sent", "boolean", false)
        ]
      }),
      node("n2", "elixir_code", {260, 250}, %{
        "name" => "Provision Account",
        "code" => ~S"""
        new_state = state
          |> Map.put("account_provisioned", true)
          |> Map.put("onboarding_step", "provisioned")
        {input, new_state}
        """
      }),
      node("n3", "elixir_code", {470, 250}, %{
        "name" => "Send Welcome",
        "code" => ~S"""
        new_state = state
          |> Map.put("welcome_sent", true)
          |> Map.put("onboarding_step", "welcomed")
        {input, new_state}
        """
      }),
      node("n4", "delay", {680, 250}, %{
        "name" => "Wait Day 1",
        "duration_ms" => 10,
        "max_duration_ms" => 1_000
      }),
      node("n5", "elixir_code", {890, 250}, %{
        "name" => "Check Activity",
        "code" => ~S"""
        is_active = input["already_active"] == true or input["plan"] == "enterprise"
        new_state = Map.put(state, "is_active", is_active)
        result = Map.put(input, "is_active", is_active)
        {result, new_state}
        """
      }),
      node("n6", "condition", {1100, 250}, %{
        "name" => "Is Active?",
        "expression" => ~S|if input["is_active"] == true, do: 0, else: 1|,
        "branch_labels" => %{
          "0" => "Active",
          "1" => "Inactive"
        }
      }),
      node("n7", "elixir_code", {1320, 100}, %{
        "name" => "Complete Onboarding",
        "code" => ~S"""
        new_state = state
          |> Map.put("onboarding_step", "completed")
          |> Map.put("is_active", true)
        {input, new_state}
        """
      }),
      node("n8", "end", {1540, 100}, %{
        "name" => "End (Active)",
        "response_schema" => [
          field("account_provisioned", "boolean", true),
          field("welcome_sent", "boolean", true),
          field("is_active", "boolean", true),
          field("onboarding_step", "string", true)
        ],
        "response_mapping" => [
          mapping("account_provisioned"),
          mapping("welcome_sent"),
          mapping("is_active"),
          mapping("onboarding_step")
        ]
      }),
      node("n9", "elixir_code", {1320, 400}, %{
        "name" => "Send Nudge",
        "code" => ~S"""
        new_state = state
          |> Map.put("nudge_sent", true)
          |> Map.put("onboarding_step", "nudged")
        {input, new_state}
        """
      }),
      node("n10", "end", {1540, 400}, %{
        "name" => "End (Nudged)",
        "response_schema" => [
          field("account_provisioned", "boolean", true),
          field("welcome_sent", "boolean", true),
          field("is_active", "boolean", true),
          field("nudge_sent", "boolean", true),
          field("onboarding_step", "string", true)
        ],
        "response_mapping" => [
          mapping("account_provisioned"),
          mapping("welcome_sent"),
          mapping("is_active"),
          mapping("nudge_sent"),
          mapping("onboarding_step")
        ]
      })
    ]
  end
end
