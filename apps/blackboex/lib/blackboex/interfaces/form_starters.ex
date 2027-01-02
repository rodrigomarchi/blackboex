defmodule Blackboex.Interfaces.FormStarters do
  @moduledoc """
  Forms that work from the first minute. Each one creates a table, a flow that writes the answers
  in it, and the form. The last one searches documents instead. The person changes the three as they want.
  """

  import Blackboex.Samples.FlowTemplates.Builder

  # `{name, type of the form, required, options}`. The options of a file are its kinds
  @starters [
    %{
      id: "contact",
      name: "Contact us",
      icon: "hero-envelope",
      color: "accent-sky",
      description: "A message from anyone, with a way to answer",
      table: "Messages",
      form: %{
        title: "Contact us",
        description: "Tell us what you need. We answer by email.",
        color: "blue",
        submit_label: "Send message"
      },
      fields: [
        {"name", "text", true, []},
        {"email", "email", true, []},
        {"message", "long_text", true, []}
      ]
    },
    %{
      id: "event",
      name: "Event sign-up",
      icon: "hero-ticket",
      color: "accent-violet",
      description: "Who comes, how many, and what they need",
      table: "Guests",
      form: %{
        title: "Save your place",
        description: "Fill this in and we save your place at the event.",
        color: "violet",
        submit_label: "Sign up",
        done_message: "Your place is saved. See you there!"
      },
      fields: [
        {"name", "text", true, []},
        {"email", "email", true, []},
        {"people", "count", true, []},
        {"ticket", "choice", true, ["Standard", "Student", "VIP"]},
        {"notes", "long_text", false, []}
      ]
    },
    %{
      id: "feedback",
      name: "Feedback",
      icon: "hero-star",
      color: "accent-amber",
      description: "How it was, and what to improve",
      table: "Feedback",
      form: %{
        title: "How was it?",
        description: "It takes one minute and helps us a lot.",
        color: "amber",
        submit_label: "Send feedback"
      },
      fields: [
        {"rating", "choice", true, ["Great", "Good", "Not good"]},
        {"comments", "long_text", false, []},
        {"email", "email", false, []}
      ]
    },
    %{
      id: "expense",
      name: "Expense receipts",
      icon: "hero-receipt-percent",
      color: "accent-teal",
      description: "What somebody paid, with a photo or a PDF of the receipt",
      table: "Expenses",
      form: %{
        title: "Send a receipt",
        description: "Take a photo of the receipt, or send its PDF.",
        color: "teal",
        access: "project",
        submit_label: "Send receipt",
        done_message: "Your receipt is saved."
      },
      fields: [
        {"description", "text", true, []},
        {"amount", "number", true, []},
        {"day", "date", true, []},
        {"receipt", "file", true, ["image", "pdf"]}
      ]
    },
    %{
      id: "request",
      name: "Request with approval",
      icon: "hero-hand-raised",
      color: "accent-emerald",
      description: "The team asks, and a person approves",
      table: "Requests",
      approval: %{
        "title" => "{{input.kind}}: {{input.title}}",
        "message" => "{{input.reason}}"
      },
      form: %{
        title: "New request",
        description: "Ask for a purchase, time off or access. You need the approval of a person.",
        color: "emerald",
        access: "project",
        submit_label: "Send request",
        done_message: "Your request was sent. A person decides about it now."
      },
      fields: [
        {"title", "text", true, []},
        {"kind", "choice", true, ["Purchase", "Time off", "Access"]},
        {"amount", "number", false, []},
        {"reason", "long_text", true, []}
      ]
    },
    %{
      id: "search",
      name: "Search in documents",
      icon: "hero-book-open",
      color: "accent-amber",
      description: "A question, and what the documents say about it. Needs no AI",
      documents: %{
        name: "Rules of the team",
        description: "Holidays, expenses and working from home."
      },
      texts: [
        {"Holidays",
         """
         # How many days

         Each person has 25 days a year. The days that you do not use go to March of the next year.

         # How to ask for them

         Ask at least two weeks before, in the form of requests. In July and August, one month before.
         """},
        {"Expenses",
         """
         # What the company pays

         Train, taxi to the airport, hotel up to 140 euros a night, and meals up to 45 euros a day.

         # How to get the money back

         Send the receipt before the end of the month. The money comes with the next salary.
         """},
        {"Working from home",
         """
         # Which days

         Up to three days a week. The whole team meets in the office on Tuesdays.

         # What you get

         A chair, a screen and 30 euros a month for the internet.
         """}
      ],
      form: %{
        title: "What do our rules say?",
        description: "Ask about holidays, expenses or working from home.",
        color: "amber",
        access: "project",
        submit_label: "Search",
        ending: "result"
      },
      fields: [
        {"question", "text", true, []}
      ]
    }
  ]

  # The page shows Markdown
  @answer ~S"""
  text =
    if input == [] do
      "The documents say nothing about it. Try other words."
    else
      Enum.map_join(input, "\n\n", fn piece ->
        "**#{piece["document"]}**\n\n#{piece["text"]}"
      end)
    end

  {text, state}
  """

  @spec all() :: [map()]
  def all, do: @starters

  @doc "What `Blackboex.Interfaces.Starters` creates for one of them."
  @spec plan(map()) :: map()
  def plan(starter) do
    fields =
      for {name, type, _required, _options} <- starter.fields,
          do: %{name: name, type: number(type)}

    %{
      data: data(starter),
      definition: &flow_definition(starter, &1),
      page: Map.put(starter.form, :fields, fields)
    }
  end

  # ── Data ─────────────────────────────────────────────────────

  defp data(%{documents: documents, texts: texts}), do: {:documents, documents, texts}

  defp data(starter) do
    columns =
      for {name, type, required, options} <- starter.fields do
        type = if type == "email", do: "text", else: number(type)
        options = if type == "choice", do: options, else: []
        %{name: name, type: type, required: required, options: options}
      end

    status = %{name: "status", type: "choice", options: ["Waiting", "Approved", "Rejected"]}
    columns = if starter[:approval], do: columns ++ [status], else: columns
    {:table, %{name: starter.table, columns: columns}, []}
  end

  # Of things that are whole: nobody comes with half a person
  defp number("count"), do: "number"
  defp number(type), do: type

  # ── Flow ─────────────────────────────────────────────────────

  defp flow_definition(%{approval: approval} = starter, table) do
    nodes = [
      start(starter),
      insert(starter, table, %{"status" => "Waiting"}),
      node("n3", "approval", {530, 200}, Map.put(approval, "name", "Decide")),
      set_status("n4", "Approved", table, {770, 110}),
      set_status("n5", "Rejected", table, {770, 300}),
      node("n6", "end", {1010, 110}, %{"name" => "Approved"}),
      node("n7", "end", {1010, 300}, %{"name" => "Rejected"})
    ]

    connections = [
      {"n1", "n2"},
      {"n2", "n3"},
      {"n3", "n4"},
      {"n3", 1, "n5"},
      {"n4", "n6"},
      {"n5", "n7"}
    ]

    definition(nodes, edges(connections))
  end

  defp flow_definition(%{documents: _documents} = starter, collection) do
    nodes = [
      start(starter),
      node("n2", "knowledge", {290, 200}, %{
        "name" => "Search in #{collection.name}",
        "collection_id" => collection.id,
        "query" => "{{input.question}}",
        "limit" => 3
      }),
      node("n3", "elixir_code", {530, 200}, %{"name" => "Write the answer", "code" => @answer}),
      node("n4", "end", {770, 200}, %{"name" => "End"})
    ]

    definition(nodes, linear_edges(4))
  end

  defp flow_definition(starter, table) do
    nodes = [
      start(starter),
      insert(starter, table, %{}),
      node("n3", "end", {530, 200}, %{"name" => "End"})
    ]

    definition(nodes, linear_edges(3))
  end

  defp start(starter) do
    fields =
      for {name, type, required, options} <- starter.fields do
        case type do
          "number" -> field(name, "float", required, %{"min" => 0})
          "count" -> field(name, "integer", required, %{"min" => 1})
          "choice" -> field(name, "string", required, %{"enum" => options})
          "file" -> field(name, "file", required, %{"kinds" => options})
          _text -> field(name, "string", required)
        end
      end

    node("n1", "start", {50, 200}, %{"name" => "Form", "payload_schema" => fields})
  end

  defp insert(starter, table, values) do
    values =
      for {name, _type, _required, _options} <- starter.fields,
          into: values,
          do: {name, "{{input.#{name}}}"}

    node("n2", "table", {290, 200}, %{
      "name" => "Save in #{table.name}",
      "table_id" => table.id,
      "operation" => "insert",
      "values" => values,
      "state_key" => "saved"
    })
  end

  defp set_status(id, status, table, position) do
    node(id, "table", position, %{
      "name" => "Mark as #{status}",
      "table_id" => table.id,
      "operation" => "update",
      "filters" => [%{"column" => "id", "operator" => "eq", "value" => "{{state.saved.id}}"}],
      "values" => %{"status" => status}
    })
  end
end
