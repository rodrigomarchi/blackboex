defmodule Blackboex.Samples.FlowTemplates.DataPipeline do
  @moduledoc """
  Data Pipeline template.

  A 5-node linear flow that transforms data through multiple stages,
  testing deep state mutation chains and data accumulation.

  ## Flow graph

      Start (records: list of maps)
        → Parse Records (elixir_code — extract/validate)
        → Enrich Data (elixir_code — compute derived fields)
        → Aggregate (elixir_code — summary stats)
        → End (response mapping)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the Data Pipeline flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "data_pipeline",
      name: "Data Pipeline",
      description:
        "A multi-stage pipeline that parses, enriches, and aggregates records — tests deep state mutation chains",
      category: "Data Processing",
      icon: "hero-funnel",
      definition: definition()
    }
  end

  @doc "Returns the raw BlackboexFlow definition map."
  @spec definition() :: map()
  def definition, do: definition(nodes(), linear_edges(5))

  defp nodes do
    [
      # ── n1: Start ──
      node("n1", "start", {50, 200}, %{
        "name" => "Start",
        "execution_mode" => "sync",
        "timeout" => 15_000,
        "payload_schema" => [
          field("records", "array", true, %{"item_type" => "object"})
        ],
        "state_schema" => [
          %{
            "name" => "parsed",
            "type" => "array",
            "required" => false,
            "constraints" => %{"item_type" => "object"},
            "initial_value" => []
          },
          %{
            "name" => "enriched",
            "type" => "array",
            "required" => false,
            "constraints" => %{"item_type" => "object"},
            "initial_value" => []
          },
          variable("total_amount", "float", 0.0),
          variable("record_count", "integer", 0),
          variable("avg_amount", "float", 0.0)
        ]
      }),

      # ── n2: Parse Records ──
      node("n2", "elixir_code", {280, 200}, %{
        "name" => "Parse Records",
        "code" => ~S"""
        records = input["records"] || []

        parsed =
          Enum.map(records, fn rec ->
            %{
              "name" => rec["name"] || "unknown",
              "amount" => (rec["amount"] || 0) * 1.0,
              "category" => rec["category"] || "other"
            }
          end)

        {input, Map.put(state, "parsed", parsed)}
        """
      }),

      # ── n3: Enrich Data ──
      node("n3", "elixir_code", {510, 200}, %{
        "name" => "Enrich Data",
        "code" => ~S"""
        parsed = state["parsed"]

        enriched =
          Enum.map(parsed, fn rec ->
            tier =
              cond do
                rec["amount"] >= 100 -> "premium"
                rec["amount"] >= 50 -> "standard"
                true -> "basic"
              end

            Map.put(rec, "tier", tier)
          end)

        {input, Map.put(state, "enriched", enriched)}
        """
      }),

      # ── n4: Aggregate ──
      node("n4", "elixir_code", {740, 200}, %{
        "name" => "Aggregate",
        "code" => ~S"""
        enriched = state["enriched"]
        count = length(enriched)
        total = Enum.reduce(enriched, 0.0, fn rec, acc -> acc + rec["amount"] end)
        avg = if count > 0, do: total / count, else: 0.0

        new_state = state
          |> Map.put("record_count", count)
          |> Map.put("total_amount", total)
          |> Map.put("avg_amount", avg)

        {input, new_state}
        """
      }),

      # ── n5: End ──
      node("n5", "end", {970, 200}, %{
        "name" => "End",
        "response_schema" => [
          field("record_count", "integer", true),
          field("total_amount", "float", true),
          field("avg_amount", "float", true)
        ],
        "response_mapping" => [
          mapping("record_count"),
          mapping("total_amount"),
          mapping("avg_amount")
        ]
      })
    ]
  end
end
