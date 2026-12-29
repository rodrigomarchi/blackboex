defmodule Blackboex.Samples.FlowTemplates.DataEnrichmentChain do
  @moduledoc """
  Data Enrichment Chain template.

  Tries a primary enrichment source (HTTP call), and on "miss" falls back to a
  secondary source. Because BlackboexFlow does not support fan-in, each branch
  owns its own merge and end node.

  ## Flow graph

      Start → Prepare Query → Fetch Primary (http_request) → Check Primary
        → Source 1 Found? (2-way)
          → 0: Extract Primary  → Merge Primary  → End (Primary)
          → 1: Fetch Fallback (http_request) → Check Fallback
                → Extract Fallback → Merge Fallback → End (Fallback)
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
          {"n6", "n7"},
          {"n7", "n8"},
          {"n5", 1, "n9"},
          {"n9", "n10"},
          {"n10", "n11"},
          {"n11", "n12"},
          {"n12", "n13"}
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
      node("n7", "elixir_code", {1320, 120}, %{
        "name" => "Merge Primary",
        "code" => ~S"""
        {input, state}
        """
      }),
      node("n8", "end", {1540, 120}, %{
        "name" => "End (Primary)",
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
      }),
      node("n9", "http_request", {1100, 380}, %{
        "name" => "Fetch Fallback",
        "method" => "GET",
        "url" => "https://httpbin.org/anything?email={{state.query}}&source=fallback",
        "timeout_ms" => 10_000,
        "max_retries" => 1,
        "expected_status" => [200]
      }),
      node("n10", "elixir_code", {1320, 380}, %{
        "name" => "Check Fallback",
        "code" => ~S"""
        new_state = Map.put(state, "sources_tried", 2)
        {input, new_state}
        """
      }),
      node("n11", "elixir_code", {1540, 380}, %{
        "name" => "Extract Fallback",
        "code" => ~S"""
        new_state = state
          |> Map.put("source", "fallback")
          |> Map.put("confidence", 60)
          |> Map.put("enriched_name", "Fallback Match")
          |> Map.put("enriched_company", "FallbackCorp")
        {input, new_state}
        """
      }),
      node("n12", "elixir_code", {1760, 380}, %{
        "name" => "Merge Fallback",
        "code" => ~S"""
        {input, state}
        """
      }),
      node("n13", "end", {1980, 380}, %{
        "name" => "End (Fallback)",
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
