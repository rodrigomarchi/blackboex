defmodule Blackboex.Samples.FlowTemplates.InvoiceReader do
  @moduledoc """
  Invoice Reader template.

  A model reads a PDF or a photo of an invoice and gives its data as fields.

  ## Flow graph

      Start (invoice, a file)
        → Read the Invoice (ai, answers with fields)
        → End
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the Invoice Reader flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "invoice_reader",
      name: "Invoice Reader",
      description: "AI reads a PDF or a photo of an invoice, and gives its data as fields",
      category: "AI & LLM",
      icon: "hero-document-magnifying-glass",
      definition: definition(nodes(), linear_edges(3))
    }
  end

  defp nodes do
    [
      node("n1", "start", {50, 200}, %{
        "name" => "Start",
        "payload_schema" => [
          field("invoice", "file", true, %{"kinds" => ["image", "pdf"]})
        ]
      }),
      node("n2", "ai", {290, 200}, %{
        "name" => "Read the Invoice",
        "instructions" => """
        Read the invoice in {{input.invoice.name}} and give its data.

        Write the dates as YYYY-MM-DD, and the currency with its three letters. When something is \
        not in the invoice, leave it empty. Never guess a number.
        """,
        "answer_format" => "fields",
        "answer_fields" => [
          field("supplier", "string", true),
          field("number", "string", true),
          field("due_date", "string", false),
          field("currency", "string", false),
          field("total", "float", true)
        ]
      }),
      node("n3", "end", {530, 200}, %{"name" => "End"})
    ]
  end
end
