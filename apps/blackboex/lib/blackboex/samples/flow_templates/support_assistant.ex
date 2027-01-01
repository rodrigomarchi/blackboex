defmodule Blackboex.Samples.FlowTemplates.SupportAssistant do
  @moduledoc """
  Support Assistant template.

  A model reads the message of a customer, classifies it and writes a reply. A person reviews
  the reply before it goes on.

  ## Flow graph

      Start (customer, message)
        → Keep the Message (elixir_code)
        → Write the Reply (ai, answers with fields)
        → Review the Reply (approval)
          → Port 0: End (Approved)
          → Port 1: End (Not Approved)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the Support Assistant flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "support_assistant",
      name: "Support Assistant",
      description:
        "AI reads the message of a customer and writes the reply, and a person approves it",
      category: "AI & LLM",
      icon: "hero-sparkles",
      definition: definition()
    }
  end

  @doc false
  @spec definition() :: map()
  def definition do
    connections = [{"n1", "n2"}, {"n2", "n3"}, {"n3", "n4"}, {"n4", "n5"}, {"n4", 1, "n6"}]
    definition(nodes(), edges(connections))
  end

  defp nodes do
    [
      node("n1", "start", {50, 200}, %{
        "name" => "Start",
        "execution_mode" => "async",
        "payload_schema" => [
          field("customer", "string", true, %{"min_length" => 1}),
          field("message", "string", true, %{"min_length" => 1})
        ],
        "state_schema" => [
          variable("customer", "string", ""),
          variable("message", "string", ""),
          variable("reply", "object", %{}),
          variable("approval", "object", %{})
        ]
      }),
      node("n2", "elixir_code", {290, 200}, %{
        "name" => "Keep the Message",
        "code" => ~S"""
        {input, Map.merge(state, Map.take(input, ["customer", "message"]))}
        """
      }),
      node("n3", "ai", {530, 200}, %{
        "name" => "Write the Reply",
        "instructions" => """
        Read the message that {{input.customer}} sent to our support team. Choose its subject \
        and say if it is urgent.

        Write a short and kind reply in the language of the customer. Do not promise a date or \
        a refund. Do not say what the team did or is doing, or how the shop works: you do not \
        know it. When something is missing, ask for it.
        """,
        "answer_format" => "fields",
        "answer_fields" => [
          field("subject", "string", true, %{
            "enum" => ["billing", "problem", "question", "other"]
          }),
          field("urgent", "boolean", true),
          field("text", "string", true, %{"min_length" => 1})
        ],
        "state_key" => "reply"
      }),
      node("n4", "approval", {770, 200}, %{
        "name" => "Review the Reply",
        "title" => "Send this reply to {{state.customer}}?",
        "message" => "{{state.message}}",
        "expires_in_hours" => 48
      }),
      node("n5", "end", {1010, 110}, answer("End (Approved)")),
      node("n6", "end", {1010, 300}, answer("End (Not Approved)"))
    ]
  end

  defp answer(name) do
    %{
      "name" => name,
      "response_schema" => [field("reply", "object", true), field("approval", "object", true)],
      "response_mapping" => [mapping("reply"), mapping("approval")]
    }
  end
end
