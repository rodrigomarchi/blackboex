defmodule Blackboex.Samples.FlowTemplates.QuoteApproval do
  @moduledoc """
  Quote for a Customer template.

  A customer without an account accepts or refuses a quote, in a page with its own address. A second
  flow receives the address and writes the message. To send it, add an HTTP Request step there.

  ## Flow graph

      Start (customer, email, service, total)
        → Ask the Customer (approval, with a link)
          → Port 0: Confirm the Order (elixir_code) → End (Accepted)
          → Port 1: Tell the Sales Team (elixir_code) → End (Refused)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the Quote for a Customer flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "quote_approval",
      name: "Quote for a Customer",
      description:
        "A customer without an account accepts or refuses a quote, with a link that another flow sends",
      category: "Business Operations",
      icon: "hero-link",
      definition: definition(),
      needs: %{flows: [link_sender()]}
    }
  end

  @doc false
  @spec definition() :: map()
  def definition do
    nodes = [
      node("n1", "start", {50, 200}, %{
        "name" => "Start",
        "payload_schema" => [
          field("customer", "string", true, %{"min_length" => 1}),
          field("email", "string", true),
          field("service", "string", true, %{"min_length" => 1}),
          field("total", "float", true, %{"min" => 0})
        ],
        "state_schema" => [variable("result", "string", "")]
      }),
      node("n2", "approval", {290, 200}, %{
        "name" => "Ask the Customer",
        "title" => "Quote: {{input.service}}",
        "message" =>
          "Hello {{input.customer}},\n\nThe total is **{{input.total}} euros**, " <>
            "with everything that we talked about.\nWe start in the week after your answer.",
        "expires_in_hours" => 168,
        "link_flow_id" => "send-approval-link"
      }),
      node("n3", "elixir_code", {530, 100}, %{
        "name" => "Confirm the Order",
        "code" => ~S"""
        result = "#{state["approval"]["decided_by"]} accepted #{input["service"]}"
        {result, Map.put(state, "result", result)}
        """
      }),
      node("n4", "end", {770, 100}, %{"name" => "End (Accepted)"}),
      node("n5", "elixir_code", {530, 300}, %{
        "name" => "Tell the Sales Team",
        "code" => ~S"""
        reason = state["approval"]["note"] || "no reason"
        result = "#{input["customer"]} did not accept #{input["service"]}: #{reason}"
        {result, Map.put(state, "result", result)}
        """
      }),
      node("n6", "end", {770, 300}, %{"name" => "End (Refused)"})
    ]

    definition(
      nodes,
      edges([{"n1", "n2"}, {"n2", "n3"}, {"n3", "n4"}, {"n2", 1, "n5"}, {"n5", "n6"}])
    )
  end

  defp link_sender do
    nodes = [
      node("n1", "start", {50, 200}, %{
        "name" => "What to send",
        "payload_schema" => [
          field("title", "string", true),
          field("message", "string", false),
          field("link", "string", true),
          field("expires_at", "string", true),
          field("input", "object", false)
        ],
        "state_schema" => [variable("to", "string", "")]
      }),
      node("n2", "elixir_code", {290, 200}, %{
        "name" => "Write the Message",
        "code" => ~S"""
        to = (input["input"] || %{})["email"] || ""
        text = "#{input["title"]}. Answer here: #{input["link"]}"
        {%{"to" => to, "text" => text}, Map.put(state, "to", to)}
        """
      }),
      node("n3", "end", {530, 200}, %{"name" => "End"})
    ]

    %{
      slug: "send-approval-link",
      name: "Send Approval Link",
      description:
        "Writes the message with the link of an approval. Add an HTTP Request step to send it.",
      definition: definition(nodes, linear_edges(3))
    }
  end
end
