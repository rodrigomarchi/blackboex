defmodule Blackboex.Samples.FlowTemplates.OrderQuote do
  @moduledoc """
  Quote an Order template.

  Looks at three things at the same time and joins them, and then decides.

  ## Flow graph

      Start ─┬→ Look for Stock ──┐
             ├→ Price of Delivery ┼→ Add Everything → Is There Stock?
             └→ Discount ────────┘                     → 0 (yes): ────────────┐
                                                       → 1 (no): Another Date ┴→ End
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the Quote an Order flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "order_quote",
      name: "Quote an Order",
      description:
        "Looks at the stock, the delivery and the discount at the same time, and joins the results",
      category: "Business Operations",
      icon: "hero-arrows-pointing-in",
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
          {"n1", "n3"},
          {"n1", "n4"},
          {"n2", "n5"},
          {"n3", "n5"},
          {"n4", "n5"},
          {"n5", "n6"},
          {"n6", "n8"},
          {"n6", 1, "n7"},
          {"n7", "n8"}
        ])
      )

  defp nodes do
    [
      node("n1", "start", {50, 260}, %{
        "name" => "Start",
        "payload_schema" => [
          field("product", "string", true, %{"enum" => ["lamp", "table", "sofa"]}),
          field("quantity", "integer", true, %{"min" => 1}),
          field("distance_km", "integer", true, %{"min" => 0}),
          field("customer", "string", false, %{"enum" => ["new", "regular"]})
        ],
        "state_schema" => []
      }),
      node("n2", "elixir_code", {290, 80}, %{
        "name" => "Look for Stock",
        "code" => ~S"""
        shelf = %{
          "lamp" => %{"units" => 40, "price" => 60},
          "table" => %{"units" => 8, "price" => 250},
          "sofa" => %{"units" => 2, "price" => 900}
        }

        item = shelf[input["product"]]
        %{"available" => item["units"] >= input["quantity"], "price" => item["price"]}
        """
      }),
      node("n3", "elixir_code", {290, 260}, %{
        "name" => "Price of Delivery",
        "code" => ~S"""
        by_product = %{"lamp" => 1, "table" => 3, "sofa" => 5}
        %{"cost" => 10 + by_product[input["product"]] * div(input["distance_km"], 10)}
        """
      }),
      node("n4", "elixir_code", {290, 440}, %{
        "name" => "Discount",
        "code" => ~S"""
        by_customer = if input["customer"] == "regular", do: 10, else: 0
        by_quantity = if input["quantity"] >= 5, do: 5, else: 0
        {%{"percent" => by_customer + by_quantity}, Map.put(state, "quantity", input["quantity"])}
        """
      }),
      node("n5", "elixir_code", {530, 260}, %{
        "name" => "Add Everything",
        "code" => ~S"""
        # More than one step comes here, so each result is under the id of its step
        %{"n2" => stock, "n3" => delivery, "n4" => discount} = input

        products = stock["price"] * state["quantity"]
        total = products * (100 - discount["percent"]) / 100 + delivery["cost"]

        %{
          "available" => stock["available"],
          "products" => products,
          "discount_percent" => discount["percent"],
          "delivery" => delivery["cost"],
          "total" => total,
          "days" => 3
        }
        """
      }),
      node("n6", "condition", {770, 260}, %{
        "name" => "Is There Stock?",
        "expression" => ~S|if input["available"], do: 0, else: 1|,
        "branch_labels" => %{"0" => "Yes", "1" => "No"}
      }),
      node("n7", "elixir_code", {1010, 420}, %{
        "name" => "Another Date",
        "code" => ~S|Map.merge(input, %{"days" => 20, "note" => "We order it from the factory"})|
      }),
      node("n8", "end", {1250, 260}, %{"name" => "End"})
    ]
  end
end
