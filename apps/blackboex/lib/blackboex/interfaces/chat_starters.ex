defmodule Blackboex.Interfaces.ChatStarters do
  @moduledoc """
  Chats that work from the first minute: an AI step answers, and most of them use a table or
  documents. The AI can do in the table only what the chat needs, because anyone can write in a
  public one.
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @starters [
    %{
      id: "support",
      name: "Support assistant",
      icon: "hero-lifebuoy",
      color: "accent-emerald",
      description: "Answers your customers with what you write in a table",
      table: %{
        name: "Questions and answers",
        description: "What the assistant knows. It answers only with this.",
        columns: [
          %{name: "question", type: "text", required: true},
          %{name: "answer", type: "long_text", required: true}
        ]
      },
      rows: [
        %{
          "question" => "What are your opening hours?",
          "answer" => "Monday to Friday, from 9:00 to 18:00."
        },
        %{
          "question" => "How do I return a product?",
          "answer" => "You have 30 days. Send us the number of the order and we send you a label."
        },
        %{
          "question" => "How long does delivery take?",
          "answer" => "Three to five working days."
        }
      ],
      actions: ["find"],
      instructions: """
      You are the support assistant of a company, and you answer its customers.

      - Read the whole table, with no filters, before you answer. It has all that you know about
        the company
      - Answer only with what is there, and with what follows from it: open from Monday to Friday
        means closed on Sunday. Never invent a price, a date or a rule
      - When the answer is not there, say that you do not know and that the team can help
      - Be short and friendly
      """,
      page: %{
        title: "Help",
        description: "Ask us anything",
        color: "emerald",
        greeting: "Hi! What can I help you with?",
        suggestions: [
          "What are your opening hours?",
          "How do I return a product?",
          "How long does delivery take?"
        ]
      }
    },
    %{
      id: "documents",
      name: "Answers from documents",
      icon: "hero-book-open",
      color: "accent-amber",
      description: "Searches your documents, and says which ones it used",
      documents: %{
        name: "Help for customers",
        description: "How the shop works: returns, refunds and delivery of the lamps."
      },
      texts: [
        {"Returns and refunds",
         """
         # Returns

         You can return a lamp for 30 days after you receive it, with its box. Write to us with the
         number of the order, and we send you a label. The return is free.

         # Refunds

         We give the money back in 5 working days after the lamp arrives, to the card that you paid
         with. A gift card gets a new gift card.

         # What cannot come back

         Bulbs that were used, and lamps that were made to order.
         """},
        {"Delivery",
         """
         # How long it takes

         Three to five working days. To the islands, up to ten.

         # Prices

         Delivery costs 6 euros, and it is free for orders of more than 80 euros.

         # When nobody is at home

         The driver tries again on the next working day. After the second time, the lamp waits for 7
         days at the closest shop.
         """}
      ],
      instructions: """
      You answer the customers of a shop of lamps, with what its documents say.

      - Search the documents before you answer. Search again with other words when it is not there
      - Answer only with what you find. Never invent a price, a date or a rule
      - When the documents do not have the answer, say it, and that the team can help
      - Be short and friendly
      """,
      page: %{
        title: "Ask the shop",
        description: "Returns, refunds and delivery",
        color: "amber",
        greeting: "Hi! Ask me about returns, refunds or the delivery of your lamp.",
        suggestions: [
          "How long do I have to return a lamp?",
          "When is the delivery free?",
          "Can I return a bulb?"
        ]
      }
    },
    %{
      id: "requests",
      name: "Take requests",
      icon: "hero-inbox-arrow-down",
      color: "accent-violet",
      description: "Asks what is missing, and saves the request in a table",
      table: %{
        name: "Chat requests",
        description: "What people asked for in the chat.",
        columns: [
          %{name: "name", type: "text", required: true},
          %{name: "email", type: "text", required: true},
          %{name: "request", type: "long_text", required: true},
          %{name: "urgent", type: "boolean"}
        ]
      },
      rows: [],
      actions: ["insert"],
      instructions: """
      You take the requests of customers for the team.

      - Find out what the person needs, their name and their email. Ask for one thing at a time
      - When you have the three, show a summary and ask if it is right
      - After the person agrees, insert one row in the table. Never insert the same request twice
      - When the person changes a request that the team already has, agree on it again, and say in
        the new row that it takes the place of the one before
      - Then say that the team received it and answers by email. Do not promise a time
      """,
      page: %{
        title: "Talk to us",
        description: "Tell us what you need, and the team answers by email",
        color: "violet",
        greeting: "Hi! Tell me what you need and I will pass it to the team.",
        suggestions: ["I want a quote", "I have a problem with my order"]
      }
    },
    %{
      id: "orders",
      name: "Where is my order",
      icon: "hero-truck",
      color: "accent-amber",
      description: "Finds an order by its number and says how it is",
      table: %{
        name: "Orders",
        description: "The orders that customers ask about.",
        columns: [
          %{name: "number", type: "text", required: true, unique: true},
          %{
            name: "status",
            type: "choice",
            required: true,
            options: ["Preparing", "On the way", "Delivered"]
          },
          %{name: "delivery", type: "date"}
        ]
      },
      rows: [
        %{"number" => "A-1001", "status" => "On the way", "delivery" => "2027-01-08"},
        %{"number" => "A-1002", "status" => "Preparing", "delivery" => "2027-01-15"},
        %{"number" => "A-1003", "status" => "Delivered", "delivery" => "2026-12-20"}
      ],
      actions: ["find"],
      instructions: """
      You tell customers how their order is.

      - You need the number of the order, such as A-1001. Ask for it when it is missing
      - Look for exactly that number in the table, with the operator eq
      - Say the status and the date of delivery in one or two sentences
      - When there is no order with that number, ask the person to check it. Never list the
        orders, and never talk about another one
      """,
      page: %{
        title: "Where is my order?",
        description: "Have the number of your order with you",
        color: "amber",
        greeting: "Hi! What is the number of your order?",
        suggestions: ["My order is A-1001", "When does A-1002 arrive?"]
      }
    },
    %{
      id: "team",
      name: "Assistant of the team",
      icon: "hero-user-group",
      color: "accent-sky",
      description: "Writes, summarizes and reads files, only for the project",
      instructions: """
      You are the assistant of a team. You write texts, summarize, translate and give ideas. People
      can send you images, PDF files and texts to read.

      - Go straight to the result, with no introduction
      - When the request is not clear, ask one question before you start
      """,
      page: %{
        title: "Team assistant",
        description: "For texts, summaries and ideas",
        accept_files: true,
        color: "blue",
        access: "project",
        greeting: "Hi! What are we working on?",
        suggestions: [
          "Write a reply to an unhappy customer",
          "Give me five names for a project",
          "Summarize a file"
        ]
      }
    }
  ]

  @spec all() :: [map()]
  def all, do: @starters

  @doc "What `Blackboex.Interfaces.Starters` creates for one of them."
  @spec plan(map()) :: map()
  def plan(starter),
    do: %{
      data: data(starter),
      definition: &flow_definition(starter, &1),
      page: starter.page
    }

  defp data(%{table: table, rows: rows}), do: {:table, table, rows}
  defp data(%{documents: documents, texts: texts}), do: {:documents, documents, texts}
  defp data(_only_the_model), do: nil

  defp tools(_starter, nil), do: []

  defp tools(%{actions: actions}, table),
    do: [%{"type" => "table", "id" => table.id, "actions" => actions}]

  defp tools(_starter, collection), do: [%{"type" => "knowledge", "id" => collection.id}]

  defp flow_definition(starter, data) do
    nodes = [
      node("n1", "start", {50, 200}, %{
        "name" => "Message",
        "payload_schema" => [field("message", "string", true)]
      }),
      node("n2", "ai", {290, 200}, %{
        "name" => "Answer",
        "instructions" => String.trim(starter.instructions),
        "tools" => tools(starter, data)
      }),
      node("n3", "end", {530, 200}, %{"name" => "End"})
    ]

    definition(nodes, linear_edges(3))
  end
end
