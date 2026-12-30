defmodule Blackboex.Samples.FlowTemplates.Notification do
  @moduledoc """
  Notification sub-flow template.

  A simple 3-node flow intended to be used as a sub-flow by other flows.
  Receives a message and channel, formats a notification string, and returns it.

  ## Flow graph

      Start (message, channel) → Format Notification → End (formatted message)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the Notification sub-flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "notification",
      # `AllNodesDemo` finds it by this slug
      slug: "notification-sub-flow",
      name: "Notification Sub-Flow",
      description:
        "A simple sub-flow that formats and returns a notification message via a given channel",
      category: "Getting Started",
      icon: "hero-bell",
      definition: definition()
    }
  end

  @doc "Returns the raw BlackboexFlow definition map."
  @spec definition() :: map()
  def definition, do: definition(nodes(), edges(connections()))

  defp nodes do
    [
      # ── Start ──
      node("n1", "start", {50, 200}, %{
        "name" => "Start",
        "execution_mode" => "sync",
        "timeout" => 10_000,
        "payload_schema" => [
          field("message", "string", true, %{"min_length" => 1}),
          field("channel", "string", true, %{"min_length" => 1})
        ],
        "state_schema" => [
          variable("formatted", "string", "")
        ]
      }),

      # ── Format Notification ──
      node("n2", "elixir_code", {300, 200}, %{
        "name" => "Format Notification",
        "code" => ~S"""
        channel = input["channel"]
        message = input["message"]
        formatted = "Notification via #{channel}: #{message}"
        {formatted, Map.put(state, "formatted", formatted)}
        """
      }),

      # ── End ──
      node("n3", "end", {550, 200}, %{
        "name" => "End",
        "response_schema" => [
          field("formatted", "string", true)
        ],
        "response_mapping" => [
          mapping("formatted")
        ]
      })
    ]
  end

  defp connections do
    [
      # Start → Format Notification
      {"n1", "n2"},
      # Format Notification → End
      {"n2", "n3"}
    ]
  end
end
