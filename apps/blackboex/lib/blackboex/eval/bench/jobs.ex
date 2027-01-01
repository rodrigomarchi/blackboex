defmodule Blackboex.Eval.Bench.Jobs do
  @moduledoc "The requests that measure how well the AI builds. See `Blackboex.Eval.Bench`."

  alias Blackboex.Eval.Bench.Job
  alias Blackboex.Samples.FlowTemplates.LeadScoring

  @spec all() :: [Job.t()]
  def all, do: flows() ++ apis() ++ playgrounds()

  # ── Flows ────────────────────────────────────────────────────

  defp flows do
    [
      %Job{
        id: "flow_discount",
        kind: :flow,
        request: """
        It receives an order: customer (text), total (number) and vip (true or false). Orders with a
        total of 500 or more get 10% of discount. VIP customers with an order of 500 or more get 5% more,
        so 15%. Below 500 nobody gets a discount. Answer with customer, discount_percent, final_total and
        missing, which is how much is missing to get to 500, or 0.
        """,
        checks: [
          flow(%{"customer" => "Ana", "total" => 500, "vip" => false}, %{
            "customer" => "Ana",
            "discount_percent" => 10,
            "final_total" => 450,
            "missing" => 0
          }),
          flow(%{"customer" => "Bo", "total" => 1000, "vip" => true}, %{
            "discount_percent" => 15,
            "final_total" => 850
          }),
          flow(%{"customer" => "Cy", "total" => 499.5, "vip" => true}, %{
            "discount_percent" => 0,
            "final_total" => 499.5,
            "missing" => 0.5
          })
        ]
      },
      %Job{
        id: "flow_open_request",
        kind: :flow,
        request: """
        It receives an order with customer (text), total (number) and vip (true or false). Orders of 500 or
        more get 10% of discount, and VIP customers get 5% more. Answer with the customer, the discount in
        percent and the final total. Orders without discount answer with a message that says how much is
        missing to get one.
        """,
        checks: [
          %{input: %{"customer" => "Ana", "total" => 500, "vip" => false}, text: "450"},
          %{input: %{"customer" => "Bo", "total" => 1000, "vip" => true}, text: "850"},
          %{input: %{"customer" => "Cy", "total" => 100, "vip" => false}, text: "400"}
        ]
      },
      %Job{
        id: "flow_tickets",
        kind: :flow,
        request: """
        It receives a support ticket with subject and message, both texts. When one of them has the word
        "refund" or "charged", in capital letters or not, the team is "billing". When one has "error" or "crash",
        the team is "technical". With words of both, billing wins. Any other ticket goes to "general".
        Answer with team and with urgent, which is true only when the message has the word "urgent".
        """,
        checks: [
          flow(%{"subject" => "REFUND please", "message" => "It is urgent"}, %{
            "team" => "billing",
            "urgent" => true
          }),
          flow(%{"subject" => "Help", "message" => "An Error, and I was charged"}, %{
            "team" => "billing",
            "urgent" => false
          }),
          flow(%{"subject" => "App crash", "message" => "Again"}, %{"team" => "technical"}),
          flow(%{"subject" => "urgent", "message" => "Opening hours?"}, %{
            "team" => "general",
            "urgent" => false
          })
        ]
      },
      %Job{
        id: "flow_cart",
        kind: :flow,
        request: """
        It receives items, a list of objects with name, price and quantity. Answer with total, the sum of price
        times quantity with 2 decimals, count, the sum of the quantities, and most_expensive, the name of the item
        with the highest price, or null when the list is empty.
        """,
        checks: [
          flow(
            %{
              "items" => [
                %{"name" => "pen", "price" => 1.1, "quantity" => 3},
                %{"name" => "lamp", "price" => 20, "quantity" => 1}
              ]
            },
            %{"total" => 23.3, "count" => 4, "most_expensive" => "lamp"}
          ),
          flow(%{"items" => []}, %{"total" => 0, "count" => 0, "most_expensive" => nil})
        ]
      },
      %Job{
        id: "flow_approval",
        kind: :flow,
        request: """
        It receives an expense with employee (text) and amount (number). Up to 100 it is approved by itself.
        Above 100 a person must decide. Answer with status, "approved" or "rejected", and decided_by, which is
        "rule" when it was automatic and "person" when somebody decided.
        """,
        checks: [
          flow(%{"employee" => "Ana", "amount" => 100}, %{
            "status" => "approved",
            "decided_by" => "rule"
          }),
          flow(
            %{"employee" => "Ana", "amount" => 101},
            %{"status" => "approved", "decided_by" => "person"},
            %{"approval" => %{"status" => "approved"}}
          ),
          flow(
            %{"employee" => "Ana", "amount" => 900},
            %{"status" => "rejected", "decided_by" => "person"},
            %{"approval" => %{"status" => "rejected", "note" => "too much"}}
          )
        ]
      },
      %Job{
        id: "flow_rates",
        kind: :flow,
        request: """
        It receives amount (number) and currency (text, such as EUR). Ask GET https://rates.example.com/v1/ and then
        the currency, which answers JSON such as {"rate": 5.5}. Answer with converted, the amount times the rate
        with 2 decimals, and currency.
        """,
        checks: [
          flow(
            %{"amount" => 10, "currency" => "EUR"},
            %{"converted" => 55, "currency" => "EUR"},
            %{
              "http_request" => %{"status" => 200, "headers" => %{}, "body" => %{"rate" => 5.5}}
            }
          ),
          flow(%{"amount" => 3, "currency" => "USD"}, %{"converted" => 3.7}, %{
            "http_request" => %{"status" => 200, "headers" => %{}, "body" => %{"rate" => 1.2345}}
          })
        ]
      },
      %Job{
        id: "flow_due_date",
        kind: :flow,
        request: """
        It receives issued_on, a date such as 2027-01-15, and days, an integer. Answer with due_on, the date that many
        days later. When it is a Saturday or a Sunday, use the next Monday. Answer also with weekday, the name of the
        day of due_on in English, such as "Monday".
        """,
        checks: [
          flow(%{"issued_on" => "2027-01-01", "days" => 7}, %{
            "due_on" => "2027-01-08",
            "weekday" => "Friday"
          }),
          flow(%{"issued_on" => "2027-01-01", "days" => 8}, %{
            "due_on" => "2027-01-11",
            "weekday" => "Monday"
          }),
          flow(%{"issued_on" => "2028-02-20", "days" => 9}, %{"due_on" => "2028-02-29"})
        ]
      },
      %Job{
        id: "flow_change_limit",
        kind: :flow,
        before: LeadScoring.definition(),
        keeps: ~w(n1 n2 n4 n5 n6 n7),
        request: "A budget of exactly 1000 must also give the 50 points.",
        checks: [
          flow(%{"name" => "Ana", "budget" => 1000}, %{"status" => "qualified", "score" => 50}),
          flow(%{"name" => "Ana", "budget" => 1001, "email" => "a@b.co"}, %{"score" => 70}),
          %{input: %{"name" => "Ana", "budget" => 999}, fails: true}
        ]
      },
      %Job{
        id: "flow_change_branch",
        kind: :flow,
        before: LeadScoring.definition(),
        keeps: ~w(n1 n2 n3 n4 n5 n6),
        request: """
        A lead that is not qualified must not make the flow fail. Answer with status "rejected", the name and the
        score instead.
        """,
        checks: [
          flow(%{"name" => "Ana", "email" => "a@b.co"}, %{
            "status" => "rejected",
            "name" => "Ana",
            "score" => 20
          }),
          flow(%{"name" => "Ana", "company" => "Co", "email" => "a@b.co"}, %{
            "status" => "qualified",
            "score" => 50
          })
        ]
      }
    ]
  end

  defp flow(input, output, outside \\ %{}),
    do: %{input: input, output: output, outside: outside}

  # ── APIs ─────────────────────────────────────────────────────

  @freight """
  @doc "The price of a delivery."
  @spec handle(map()) :: map()
  def handle(%{"weight_kg" => kg, "distance_km" => km}) when is_number(kg) and is_number(km) do
    %{price: Float.round(10 + 2 * kg + 0.5 * km, 2)}
  end

  def handle(_params), do: %{error: "weight_kg and distance_km are required"}
  """

  defp apis do
    [
      %Job{
        id: "api_freight",
        kind: :api,
        request: """
        The price of a delivery. It receives weight_kg and distance_km, numbers, and express, true or false (false when it is
        not there). The price is 10 plus 2 for each kg plus 0.5 for each km, and express costs 50% more. Answer with
        price, with 2 decimals. A weight of more than 30 kg, a weight of 0 or less, or a negative distance answers with error,
        a text, and without price.
        """,
        checks: [
          {"normal",
           ~s|assert_in_delta call(%{"weight_kg" => 5, "distance_km" => 10})["price"], 25, 0.001|},
          {"express",
           ~s|assert_in_delta call(%{"weight_kg" => 1.5, "distance_km" => 0, "express" => true})["price"], 19.5, 0.001|},
          {"limit",
           ~s|assert_in_delta call(%{"weight_kg" => 30, "distance_km" => 0, "express" => false})["price"], 70, 0.001|},
          {"too heavy",
           ~s|answer = call(%{"weight_kg" => 30.1, "distance_km" => 1}); assert answer["error"]; refute answer["price"]|},
          {"no weight", ~s|assert call(%{"weight_kg" => 0, "distance_km" => 1})["error"]|},
          {"negative", ~s|assert call(%{"weight_kg" => 1, "distance_km" => -1})["error"]|}
        ]
      },
      %Job{
        id: "api_invoice",
        kind: :api,
        request: """
        The total of an invoice. It receives lines, a list of objects with description, unit_price and quantity, and tax_percent.
        Each line with a quantity of 10 or more gets 5% of discount. Answer with subtotal (after the discounts), tax and
        total, all with 2 decimals, and lines_count. An empty list, or a line with a negative price or a quantity below 1, answers
        with error.
        """,
        checks: [
          {"discount only where it belongs",
           """
           answer = call(%{"tax_percent" => 10, "lines" => [
             %{"description" => "a", "unit_price" => 10.0, "quantity" => 10},
             %{"description" => "b", "unit_price" => 5.55, "quantity" => 2}]})
           assert_in_delta answer["subtotal"], 106.1, 0.001
           assert_in_delta answer["tax"], 10.61, 0.001
           assert_in_delta answer["total"], 116.71, 0.001
           assert answer["lines_count"] == 2
           """},
          {"empty", ~s|assert call(%{"tax_percent" => 10, "lines" => []})["error"]|},
          {"bad line",
           ~s|assert call(%{"tax_percent" => 0, "lines" => [%{"description" => "a", "unit_price" => 1, "quantity" => 0}]})["error"]|},
          {"free line",
           ~s|assert_in_delta call(%{"tax_percent" => 0, "lines" => [%{"description" => "a", "unit_price" => 0, "quantity" => 1}]})["total"], 0, 0.001|}
        ]
      },
      %Job{
        id: "api_free_slots",
        kind: :api,
        request: """
        The free times of a day. It receives minutes, how long a meeting takes, and busy, a list of objects with from and to, such as
        {"from": "09:00", "to": "10:30"}. They can be in any order and can overlap. The day goes from 09:00 to 17:00. Answer with free,
        the list of the intervals without meetings that are at least that long, as objects with from and to, in order.
        """,
        checks: [
          {"overlap and order",
           """
           busy = [%{"from" => "13:00", "to" => "14:00"}, %{"from" => "09:00", "to" => "10:30"}, %{"from" => "10:00", "to" => "11:00"}]
           assert call(%{"minutes" => 60, "busy" => busy})["free"] ==
             [%{"from" => "11:00", "to" => "13:00"}, %{"from" => "14:00", "to" => "17:00"}]
           """},
          {"an empty day",
           ~s|assert call(%{"minutes" => 30, "busy" => []})["free"] == [%{"from" => "09:00", "to" => "17:00"}]|},
          {"too short",
           """
           busy = [%{"from" => "09:20", "to" => "16:00"}]
           assert call(%{"minutes" => 30, "busy" => busy})["free"] == [%{"from" => "16:00", "to" => "17:00"}]
           """},
          {"outside of the day",
           """
           busy = [%{"from" => "08:00", "to" => "12:00"}, %{"from" => "16:30", "to" => "19:00"}]
           assert call(%{"minutes" => 30, "busy" => busy})["free"] == [%{"from" => "12:00", "to" => "16:30"}]
           """}
        ]
      },
      %Job{
        id: "api_change_insurance",
        kind: :api,
        before: [%{path: "/src/handler.ex", content: @freight, file_type: "source"}],
        request: """
        Accept also declared_value, a number that can be missing. When it is above 200, add 1% of it to the price as insurance. Answer
        also with insurance, which is 0 when there is none.
        """,
        checks: [
          {"with insurance",
           """
           answer = call(%{"weight_kg" => 5, "distance_km" => 10, "declared_value" => 1000})
           assert_in_delta answer["price"], 35, 0.001
           assert_in_delta answer["insurance"], 10, 0.001
           """},
          {"at the limit",
           ~s|assert_in_delta call(%{"weight_kg" => 5, "distance_km" => 10, "declared_value" => 200})["price"], 25, 0.001|},
          {"as before",
           ~s|answer = call(%{"weight_kg" => 5, "distance_km" => 10}); assert_in_delta answer["price"], 25, 0.001; assert answer["insurance"] == 0|},
          {"the error of before",
           ~s|assert call(%{"weight_kg" => 5})["error"] == "weight_kg and distance_km are required"|}
        ]
      }
    ]
  end

  # ── Playgrounds ──────────────────────────────────────────────

  @sales """
  sales = [
    %{region: "North", amount: 100},
    %{region: "South", amount: 250},
    %{region: "North", amount: 50}
  ]

  for sale <- sales, do: IO.puts("\#{sale.region}: \#{sale.amount}")
  """

  defp playgrounds do
    [
      %Job{
        id: "playground_statement",
        kind: :playground,
        request: """
        The balance of an account of 1000 that gets 1% of interest at the end of each month, after a payment of 100 out of it. Print
        one line for each of the first 3 months, such as "Month 1: 909.00".
        """,
        checks: ["Month 1: 909.00", "Month 2: 817.09", "Month 3: 724.26"]
      },
      %Job{
        id: "playground_change",
        kind: :playground,
        before: @sales,
        request:
          ~s(Print one line for each region with its total instead, from the highest to the lowest, such as "South: 250".),
        checks: ["South: 250\nNorth: 150"]
      }
    ]
  end
end
