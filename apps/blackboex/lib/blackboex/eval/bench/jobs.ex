defmodule Blackboex.Eval.Bench.Jobs do
  @moduledoc "The requests that measure how well the AI builds. See `Blackboex.Eval.Bench`."

  alias Blackboex.Eval.Bench.Job
  alias Blackboex.Samples.FlowTemplates.LeadScoring
  alias Blackboex.Samples.FlowTemplates.SupportTicketRouter

  @spec all() :: [Job.t()]
  def all, do: flows() ++ hard_flows() ++ apis() ++ hard_apis() ++ playgrounds()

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

  # As people write, with many steps, with many changes at once, and with the data of the project
  defp hard_flows do
    [
      %Job{
        id: "flow_open_return",
        kind: :flow,
        request: """
        Our shop takes back what people bought. In the first 30 days they get all the money. After that, until day 90, we
        give a voucher that is worth 10% more than what they paid, so that they buy again. Later than that we do not take it.
        If it came broken we always give the money, it does not matter when. We know days, paid and broken (yes or no).
        I want a message that the team can send to the customer, with the value.
        """,
        checks: [
          %{input: %{"days" => 30, "paid" => 80, "broken" => false}, text: "80"},
          %{input: %{"days" => 30, "paid" => 80, "broken" => false}, without: "88"},
          %{input: %{"days" => 31, "paid" => 80, "broken" => false}, text: "88"},
          %{input: %{"days" => 90, "paid" => 80, "broken" => false}, text: "88"},
          %{input: %{"days" => 91, "paid" => 80, "broken" => false}, without: "88"},
          %{input: %{"days" => 60, "paid" => 80, "broken" => true}, without: "88"},
          %{input: %{"days" => 400, "paid" => 80, "broken" => true}, text: "80"}
        ]
      },
      %Job{
        id: "flow_long_order",
        kind: :flow,
        tables: [
          %{
            name: "Bench coupons",
            columns: [
              %{name: "code", required: true, unique: true},
              %{name: "percent", type: "number", required: true}
            ],
            rows: [%{"code" => "TEN", "percent" => 10}, %{"code" => "HALF", "percent" => 50}]
          }
        ],
        request: """
        It receives an order: customer (text), country (text, such as PT), items (a list of objects with name, price and quantity) and
        coupon (text, can be missing or empty).
        1. An order without items fails.
        2. subtotal is the sum of price times quantity.
        3. Look for the coupon in the table Bench coupons. discount is its percent of the subtotal. Without a coupon, or with one that is not
        in the table, discount is 0.
        4. When subtotal minus discount is 200 or more, freight is 0. Below 200, ask GET https://freight.example.com/quotes/ and then
        the country, which answers JSON such as {"price": 12.5}, and that price is the freight. Do not ask when it is 0.
        5. total is subtotal minus discount plus freight.
        6. When total is above 1000, a person must approve the order.
        Answer with status ("confirmed", or "refused" when the person says no), subtotal, discount, freight and total.
        """,
        checks: long_order_checks()
      },
      %Job{
        id: "flow_reserve_stock",
        kind: :flow,
        tables: [
          %{
            name: "Bench stock",
            columns: [
              %{name: "sku", required: true, unique: true},
              %{name: "available", type: "number", required: true}
            ],
            rows: [%{"sku" => "LAMP", "available" => 5}, %{"sku" => "SOFA", "available" => 0}]
          }
        ],
        request: """
        Reserve a product of the table Bench stock. It receives sku (text) and quantity (a whole number). When the table has that sku and
        enough available, take the quantity out of available in the table, and answer with reserved true and left, how many stay.
        When there is not enough, change nothing and answer with reserved false and left, how many there are. When the sku is not in the table,
        answer with reserved false and left 0.
        """,
        checks: [
          flow(%{"sku" => "LAMP", "quantity" => 2}, %{"reserved" => true, "left" => 3}, %{
            "table" => %{"count" => 1, "rows" => [%{"sku" => "LAMP", "available" => 3}]}
          }),
          flow(%{"sku" => "LAMP", "quantity" => 5}, %{"reserved" => true, "left" => 0}, %{
            "table" => %{"count" => 1, "rows" => [%{"sku" => "LAMP", "available" => 0}]}
          }),
          # Without an answer for the table, a change of it fails
          flow(%{"sku" => "LAMP", "quantity" => 6}, %{"reserved" => false, "left" => 5}),
          flow(%{"sku" => "SOFA", "quantity" => 1}, %{"reserved" => false, "left" => 0}),
          flow(%{"sku" => "DOOR", "quantity" => 1}, %{"reserved" => false, "left" => 0})
        ]
      },
      %Job{
        id: "flow_large_change",
        kind: :flow,
        before: SupportTicketRouter.definition(),
        keeps: ~w(n4),
        request: """
        Four changes:
        1. A new category "security", when the text has "password" or "hacked". It wins over all the others, its team is "security-team" and it
        gives 40 points.
        2. A sender_email that ends in @vip.example.com gives 30 more points.
        3. A critical ticket is also sent with POST to https://hooks.example.com/alerts, as JSON with subject and assigned_team.
        4. Answer also with score, and with sla_hours: 1 for critical, 8 for normal and 48 for low.
        Everything else stays as it is.
        """,
        checks: large_change_checks()
      }
    ]
  end

  defp long_order_checks do
    asked = %{
      "http_request" => %{"status" => 200, "headers" => %{}, "body" => %{"price" => 12.5}}
    }

    decided = fn status -> %{"approval" => %{"status" => status, "note" => ""}} end

    order = fn price, quantity, more ->
      items = [%{"name" => "lamp", "price" => price, "quantity" => quantity}]
      Map.merge(%{"customer" => "Ana", "country" => "PT", "items" => items}, more)
    end

    [
      flow(
        order.(50, 2, %{"coupon" => "TEN"}),
        %{
          "status" => "confirmed",
          "subtotal" => 100,
          "discount" => 10,
          "freight" => 12.5,
          "total" => 102.5
        },
        asked
      ),
      # Without an answer for the address, to ask it fails
      flow(order.(100, 2, %{}), %{"discount" => 0, "freight" => 0, "total" => 200}),
      flow(order.(100, 2, %{"coupon" => "HALF"}), %{"freight" => 12.5, "total" => 112.5}, asked),
      flow(order.(1000, 1, %{"coupon" => "NOPE"}), %{"status" => "confirmed", "total" => 1000}),
      flow(
        order.(1001, 1, %{"coupon" => ""}),
        %{"status" => "confirmed", "total" => 1001},
        decided.("approved")
      ),
      flow(
        order.(1500, 1, %{"coupon" => "TEN"}),
        %{"status" => "refused", "discount" => 150, "total" => 1350},
        decided.("rejected")
      ),
      %{input: %{"customer" => "Ana", "country" => "PT", "items" => []}, fails: true}
    ]
  end

  defp large_change_checks do
    ticket = fn subject, body, sender, more ->
      Map.merge(%{"subject" => subject, "body" => body, "sender_email" => sender}, more)
    end

    [
      flow(
        ticket.("Login", "I was HACKED, and there is an error", "a@b.co", %{}),
        %{
          "category" => "security",
          "assigned_team" => "security-team",
          "score" => 50,
          "priority" => "critical",
          "status" => "escalated",
          "sla_hours" => 1
        },
        %{"http_request" => %{"status" => 200, "headers" => %{}, "body" => %{}}}
      ),
      flow(ticket.("Hi", "A question", "ana@vip.example.com", %{}), %{
        "category" => "general",
        "score" => 40,
        "priority" => "normal",
        "status" => "queued",
        "sla_hours" => 8
      }),
      flow(ticket.("Hi", "A question", "a@b.co", %{}), %{
        "score" => 10,
        "priority" => "low",
        "status" => "backlog",
        "sla_hours" => 48
      }),
      flow(ticket.("Crash", "Again", "a@b.co", %{}), %{
        "category" => "engineering",
        "assigned_team" => "eng-team",
        "score" => 30,
        "sla_hours" => 8
      })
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

  @cart_handler """
  @doc "The total of a cart."
  @spec handle(map()) :: map()
  def handle(%{"items" => [_ | _] = items}) do
    subtotal = Cart.subtotal(items)
    tax = Cart.tax(subtotal)
    %{subtotal: subtotal, tax: tax, total: Float.round(subtotal + tax, 2)}
  end

  def handle(_params), do: %{error: "items is required"}
  """

  @cart_module """
  defmodule Cart do
    @moduledoc "The numbers of a cart."

    @doc "The sum of the items."
    @spec subtotal([map()]) :: float()
    def subtotal(items) do
      items |> Enum.map(&(&1["price"] * &1["quantity"])) |> Enum.sum() |> Kernel./(1) |> Float.round(2)
    end

    @doc "20% of the value."
    @spec tax(number()) :: float()
    def tax(value), do: Float.round(value * 0.2, 2)
  end
  """

  defp hard_apis do
    [
      %Job{
        id: "api_open_rental",
        kind: :api,
        request: """
        I rent bikes and want to know how much to charge. It is 5 for each hour, but nobody pays more than 20 for one day, and who stays
        with it for 3 days or more gets 10% off of everything. I send taken_at and returned_at, such as 2027-01-10T09:00, and I need the price.
        """,
        checks: [
          {"two hours",
           ~s|assert_in_delta call(%{"taken_at" => "2027-01-10T09:00", "returned_at" => "2027-01-10T11:00"})["price"], 10, 0.001|},
          {"the most of a day",
           ~s|assert_in_delta call(%{"taken_at" => "2027-01-10T09:00", "returned_at" => "2027-01-10T18:00"})["price"], 20, 0.001|},
          {"two days",
           ~s|assert_in_delta call(%{"taken_at" => "2027-01-10T00:00", "returned_at" => "2027-01-12T00:00"})["price"], 40, 0.001|},
          {"three days",
           ~s|assert_in_delta call(%{"taken_at" => "2027-02-27T00:00", "returned_at" => "2027-03-02T00:00"})["price"], 54, 0.001|},
          {"returned before",
           ~s|refute call(%{"taken_at" => "2027-01-10T09:00", "returned_at" => "2027-01-09T09:00"})["price"]|},
          {"not a date",
           ~s|refute call(%{"taken_at" => "yesterday", "returned_at" => "2027-01-09T09:00"})["price"]|}
        ]
      },
      %Job{
        id: "api_points_table",
        kind: :api,
        tables: [
          %{
            name: "Bench points",
            columns: [
              %{name: "customer", required: true, unique: true},
              %{name: "points", type: "number", required: true}
            ],
            rows: [%{"customer" => "ana", "points" => 30}]
          }
        ],
        request: """
        The points of our customers are in the table Bench points, one row for each customer. It receives action, customer and points.
        "add" adds the points, also for a customer who is not there yet. "spend" takes them out, and when the customer has less than that it
        answers with error and changes nothing. "balance" does not need points. All of them answer with customer and points, which is what the
        customer has now, 0 for who is not in the table. Points to add or spend are a whole number above 0. Any other value, or any other
        action, answers with error.
        """,
        checks: [
          {"add, spend and balance",
           """
           assert call(%{"action" => "add", "customer" => "bo", "points" => 10})["points"] == 10
           assert call(%{"action" => "add", "customer" => "bo", "points" => 5})["points"] == 15
           assert call(%{"action" => "spend", "customer" => "bo", "points" => 15})["points"] == 0
           assert call(%{"action" => "balance", "customer" => "bo"}) == %{"customer" => "bo", "points" => 0}
           """},
          {"not enough",
           """
           call(%{"action" => "add", "customer" => "bo", "points" => 10})
           assert call(%{"action" => "spend", "customer" => "bo", "points" => 11})["error"]
           assert call(%{"action" => "balance", "customer" => "bo"})["points"] == 10
           """},
          {"nobody",
           """
           assert call(%{"action" => "balance", "customer" => "cy"})["points"] == 0
           assert call(%{"action" => "spend", "customer" => "cy", "points" => 1})["error"]
           """},
          {"wrong values",
           """
           for points <- [0, -1, 1.5, "3", nil],
               do: assert call(%{"action" => "add", "customer" => "bo", "points" => points})["error"]
           assert call(%{"action" => "steal", "customer" => "bo", "points" => 1})["error"]
           assert call(%{"action" => "balance", "customer" => "bo"})["points"] == 0
           """}
        ]
      },
      %Job{
        id: "api_large_change",
        kind: :api,
        before: [
          %{path: "/src/handler.ex", content: @cart_handler, file_type: "source"},
          %{path: "/src/cart.ex", content: @cart_module, file_type: "source"}
        ],
        request: """
        Four changes:
        1. Accept coupon, which can be missing: TEN takes 10% out of every item, and FREESHIP makes the shipping 0. Any other one answers with error.
        2. Add shipping: 15, and 0 when the subtotal minus the discount is 100 or more.
        3. An item with category "book" pays no tax. The others pay 20% of what they cost after the discount.
        4. Answer also with discount and shipping, and with lines, a list with name and total of each item, before the discount and the tax.
        subtotal stays without the discount, and total is what the customer pays.
        """,
        checks: [
          {"all together",
           """
           items = [%{"name" => "b", "price" => 50, "quantity" => 1, "category" => "book"}, %{"name" => "l", "price" => 40, "quantity" => 2}]
           answer = call(%{"items" => items, "coupon" => "TEN"})
           assert_in_delta answer["subtotal"], 130, 0.001
           assert_in_delta answer["discount"], 13, 0.001
           assert_in_delta answer["tax"], 14.4, 0.001
           assert_in_delta answer["shipping"], 0, 0.001
           assert_in_delta answer["total"], 131.4, 0.001
           assert [%{"name" => "b", "total" => b}, %{"name" => "l", "total" => l}] = answer["lines"]
           assert b == 50 and l == 80
           """},
          {"shipping",
           """
           cart = fn price, more -> call(Map.merge(%{"items" => [%{"name" => "l", "price" => price, "quantity" => 1}]}, more)) end
           assert_in_delta cart.(10, %{})["total"], 27, 0.001
           assert_in_delta cart.(10, %{"coupon" => "FREESHIP"})["total"], 12, 0.001
           assert_in_delta cart.(100, %{})["total"], 120, 0.001
           assert_in_delta cart.(100, %{"coupon" => "TEN"})["total"], 123, 0.001
           assert cart.(10, %{"coupon" => "NOPE"})["error"]
           """},
          {"the error of before",
           ~s|assert call(%{"items" => []})["error"] == "items is required"|}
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
      },
      %Job{
        id: "playground_messy_text",
        kind: :playground,
        request: """
        Our old system gives this text, with numbers as people write them in Europe:

        date;value;status
        2027-02-03;200,00;paid
        2027-01-15;100,50;paid
        2027-01-20;80,00;refunded
        2027-02-10;1.050,25;paid
        2027-01-31;50,00;paid

        Print one line for each month with the sum of what was paid, the oldest first, such as "2026-12: 99.90". The last line is the month with
        the highest sum, such as "Best month: 2026-12".
        """,
        checks: ["2027-01: 150.50\n2027-02: 1250.25", "Best month: 2027-02"]
      }
    ]
  end
end
