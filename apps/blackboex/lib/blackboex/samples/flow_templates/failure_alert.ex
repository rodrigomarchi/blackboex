defmodule Blackboex.Samples.FlowTemplates.FailureAlert do
  @moduledoc """
  Failure Alert template.

  Runs when another flow fails, and turns what it receives into a text that a person understands.
  To send it, add an HTTP Request step after the text.

  ## Flow graph

      Start (what failed) → Write the Alert → End
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the Failure Alert flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "failure_alert",
      name: "Failure Alert",
      description: "Runs when another flow fails, and says which step failed and why",
      category: "DevOps & Monitoring",
      icon: "hero-bell-alert",
      definition: definition()
    }
  end

  @doc "Returns the raw BlackboexFlow definition map."
  @spec definition() :: map()
  def definition do
    nodes = [
      node("n1", "start", {50, 200}, %{
        "name" => "What failed",
        "payload_schema" => [
          field("flow_name", "string", true),
          field("error", "string", false),
          field("node", "object", false),
          field("execution_id", "string", false),
          field("failed_at", "string", false)
        ],
        "state_schema" => [variable("alert", "string", "")]
      }),
      node("n2", "elixir_code", {290, 200}, %{
        "name" => "Write the Alert",
        "code" => ~S"""
        step = (input["node"] || %{})["name"] || "an unknown step"
        alert = "#{input["flow_name"]} failed in #{step}: #{input["error"]}"
        {alert, Map.put(state, "alert", alert)}
        """
      }),
      node("n3", "end", {530, 200}, %{"name" => "End"})
    ]

    definition(nodes, linear_edges(3))
  end
end
