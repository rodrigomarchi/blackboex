defmodule Blackboex.Samples.FlowTemplates.DataEnrichmentChain do
  @moduledoc """
  Data Enrichment Chain template.

  Tries a primary enrichment source (HTTP call), and on "miss" falls back to a
  secondary source. Both branches join in the same end.

  ## Flow graph

      Start → Prepare Query → Fetch Primary (http_request) → Check Primary
        → Source 1 Found? (2-way)
          → 0: Extract Primary ──────────────────────────────┐
          → 1: Fetch Fallback (http_request) → Extract Fallback ┴→ End
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the Data Enrichment Chain flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "data_enrichment_chain",
      name: "Data Enrichment Chain",
      description: "Enriches records by chaining primary and fallback HTTP data sources",
      category: "Data & Enrichment",
      icon: "hero-circle-stack",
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
          {"n2", "n3"},
          {"n3", "n4"},
          {"n4", "n5"},
          {"n5", "n6"},
          {"n6", "n9"},
          {"n5", 1, "n7"},
          {"n7", "n8"},
          {"n8", "n9"}
        ])
      )

  defp nodes do
    [
      node("n1", "start", {50, 250}, %{
        "name" => "Start",
        "execution_mode" => "sync",
        "timeout" => 30_000,
        "payload_schema" => [
          field("email", "string", true, %{"min_length" => 1}),
          field("name", "string", false),
          field("company", "string", false)
        ],
        "state_schema" => [
          variable("source", "string", "none"),
          variable("confidence", "integer", 0),
          variable("enriched_name", "string", ""),
          variable("enriched_company", "string", ""),
          variable("sources_tried", "integer", 0),
          variable("query", "string", "")
        ]
      }),
      node("n2", "elixir_code", {260, 250}, %{
        "name" => "Prepare Query",
        "code" => ~S"""
        new_state = Map.put(state, "query", input["email"] || "")
        {input, new_state}
        """
      }),
      node("n3", "http_request", {470, 250}, %{
        "name" => "Fetch Primary",
        "method" => "GET",
        "url" => "https://httpbin.org/anything?email={{state.query}}&source=primary",
        "timeout_ms" => 10_000,
        "max_retries" => 1,
        "expected_status" => [200]
      }),
      node("n4", "elixir_code", {680, 250}, %{
        "name" => "Check Primary",
        "code" => ~S"""
        email = state["query"] || ""
        # Simulate primary miss when email starts with "fallback_"
        found = email != "" and not String.starts_with?(email, "fallback_")

        new_state = Map.put(state, "sources_tried", 1)
        result = Map.put(input, "found", found)
        {result, new_state}
        """
      }),
      node("n5", "condition", {890, 250}, %{
        "name" => "Source 1 Found?",
        "expression" => ~S|if input["found"] == true, do: 0, else: 1|,
        "branch_labels" => %{
          "0" => "Found",
          "1" => "Miss"
        }
      }),
      node("n6", "elixir_code", {1100, 120}, %{
        "name" => "Extract Primary",
        "code" => ~S"""
        new_state = state
          |> Map.put("source", "primary")
          |> Map.put("confidence", 90)
          |> Map.put("enriched_name", "Primary Match")
          |> Map.put("enriched_company", "PrimaryCorp")
        {input, new_state}
        """
      }),
      node("n7", "http_request", {1100, 380}, %{
        "name" => "Fetch Fallback",
        "method" => "GET",
        "url" => "https://httpbin.org/anything?email={{state.query}}&source=fallback",
        "timeout_ms" => 10_000,
        "max_retries" => 1,
        "expected_status" => [200]
      }),
      node("n8", "elixir_code", {1320, 380}, %{
        "name" => "Extract Fallback",
        "code" => ~S"""
        new_state = state
          |> Map.put("source", "fallback")
          |> Map.put("sources_tried", 2)
          |> Map.put("confidence", 60)
          |> Map.put("enriched_name", "Fallback Match")
          |> Map.put("enriched_company", "FallbackCorp")
        {input, new_state}
        """
      }),
      node("n9", "end", {1540, 250}, %{
        "name" => "End",
        "response_schema" => [
          field("source", "string", true),
          field("confidence", "integer", true),
          field("enriched_name", "string", false),
          field("enriched_company", "string", false),
          field("sources_tried", "integer", true)
        ],
        "response_mapping" => [
          mapping("source"),
          mapping("confidence"),
          mapping("enriched_name"),
          mapping("enriched_company"),
          mapping("sources_tried")
        ]
      })
    ]
  end
end
