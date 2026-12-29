defmodule Blackboex.Samples.FlowTemplates.HelloWorld do
  @moduledoc """
  Hello World "Contact Router" template.

  A flow that receives name (required), phone (optional), email (optional)
  and routes a greeting message to the appropriate delivery channel.

  Exercises all node types: start, elixir_code (4), condition (3-way), end (3).

  ## Flow graph

      Start → Validate Input → Build Contact Info → Route by Contact (3 outputs)
        → Port 0: Format Email Message → End (Email)
        → Port 1: Format Phone Message → End (Phone)
        → Port 2: No Contact Error    → End (Error)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the Hello World flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "hello_world",
      name: "Hello World",
      description: "A contact router that demonstrates validation, branching, and all node types",
      category: "Getting Started",
      icon: "hero-hand-raised",
      definition: definition()
    }
  end

  defp definition, do: definition(nodes(), edges(connections()))

  defp nodes do
    [
      # ── Start ──
      node("n1", "start", {50, 250}, %{
        "name" => "Start",
        "execution_mode" => "sync",
        "timeout" => 30_000,
        "payload_schema" => [
          field("name", "string", true, %{"min_length" => 1}),
          field("email", "string", false),
          field("phone", "string", false)
        ],
        "state_schema" => [
          variable("greeting", "string", ""),
          variable("contact_type", "string", "none"),
          variable("email", "string", nil),
          variable("phone", "string", nil),
          variable("delivered_via", "string", "")
        ]
      }),

      # ── Prepare Input (payload already validated by schema) ──
      node("n2", "elixir_code", {250, 250}, %{
        "name" => "Prepare Input",
        "code" => ~S"""
        {input, state}
        """
      }),

      # ── Build Contact Info ──
      node("n3", "elixir_code", {450, 250}, %{
        "name" => "Build Contact Info",
        "code" => ~S"""
        name = input["name"]
        greeting = "Hello, #{name}!"

        contact_type =
          cond do
            input["email"] != nil -> "email"
            input["phone"] != nil -> "phone"
            true -> "none"
          end

        new_state = Map.merge(state, %{
          "greeting" => greeting,
          "contact_type" => contact_type,
          "email" => input["email"],
          "phone" => input["phone"]
        })

        {input, new_state}
        """
      }),

      # ── Condition: Route by Contact ──
      node("n4", "condition", {650, 250}, %{
        "name" => "Route by Contact",
        "expression" => ~S"""
        cond do
          input["email"] != nil -> 0
          input["phone"] != nil -> 1
          true -> 2
        end
        """,
        "branch_labels" => %{
          "0" => "Has Email",
          "1" => "Has Phone",
          "2" => "No Contact"
        }
      }),

      # ── Branch 0: Format Email Message ──
      node("n5", "elixir_code", {900, 100}, %{
        "name" => "Format Email Message",
        "code" => ~S"""
        greeting = state["greeting"]
        email = state["email"]

        result = %{
          "channel" => "email",
          "to" => email,
          "message" => greeting
        }

        {result, Map.put(state, "delivered_via", "email")}
        """
      }),

      # ── Branch 1: Format Phone Message ──
      node("n6", "elixir_code", {900, 300}, %{
        "name" => "Format Phone Message",
        "code" => ~S"""
        greeting = state["greeting"]
        phone = state["phone"]

        result = %{
          "channel" => "phone",
          "to" => phone,
          "message" => greeting
        }

        {result, Map.put(state, "delivered_via", "phone")}
        """
      }),

      # ── Branch 2: No Contact Error ──
      node("n7", "elixir_code", {900, 500}, %{
        "name" => "No Contact Error",
        "code" => ~S"""
        result = %{"error" => "no contact info provided"}

        {result, Map.put(state, "delivered_via", "none")}
        """
      }),

      # ── End nodes ──
      node("n8", "end", {1150, 100}, %{
        "name" => "End (Email)",
        "response_schema" => [
          field("channel", "string", true),
          field("to", "string", true),
          field("message", "string", true)
        ],
        "response_mapping" => [
          mapping("channel", "delivered_via"),
          mapping("to", "email"),
          mapping("message", "greeting")
        ]
      }),
      node("n9", "end", {1150, 300}, %{
        "name" => "End (Phone)",
        "response_schema" => [
          field("channel", "string", true),
          field("to", "string", true),
          field("message", "string", true)
        ],
        "response_mapping" => [
          mapping("channel", "delivered_via"),
          mapping("to", "phone"),
          mapping("message", "greeting")
        ]
      }),
      node("n10", "end", {1150, 500}, %{"name" => "End (Error)"})
    ]
  end

  defp connections do
    [
      # Start → Validate Input
      {"n1", "n2"},
      # Validate Input → Build Contact Info
      {"n2", "n3"},
      # Build Contact Info → Route by Contact
      {"n3", "n4"},
      # Route by Contact → Format Email (port 0)
      {"n4", "n5"},
      # Route by Contact → Format Phone (port 1)
      {"n4", 1, "n6"},
      # Route by Contact → No Contact Error (port 2)
      {"n4", 2, "n7"},
      # Format Email → End (Email)
      {"n5", "n8"},
      # Format Phone → End (Phone)
      {"n6", "n9"},
      # No Contact Error → End (Error)
      {"n7", "n10"}
    ]
  end
end
