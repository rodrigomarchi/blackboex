defmodule Blackboex.Samples.FlowTemplates.HttpEnrichment do
  @moduledoc """
  HTTP Enrichment template.

  A flow that prepares a request, calls an external HTTP API,
  and extracts data from the response. Tests http_request node
  with URL interpolation and response parsing.

  ## Flow graph

      Start (query: string)
        → Prepare Request (elixir_code — build URL params)
        → Fetch Data (http_request — GET httpbin.org/anything)
        → Extract Response (elixir_code — parse HTTP body)
        → End (response mapping)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the HTTP Enrichment flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "http_enrichment",
      name: "HTTP Enrichment",
      description:
        "Calls an external HTTP API and extracts response data — tests http_request with interpolation",
      category: "Integrations",
      icon: "hero-globe-alt",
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
        "timeout" => 30_000,
        "payload_schema" => [
          field("query", "string", true, %{"min_length" => 1})
        ],
        "state_schema" => [
          variable("query", "string", ""),
          variable("http_status", "integer", 0),
          variable("response_url", "string", ""),
          variable("method", "string", "")
        ]
      }),

      # ── n2: Prepare Request ──
      node("n2", "elixir_code", {280, 200}, %{
        "name" => "Prepare Request",
        "code" => ~S"""
        new_state = Map.put(state, "query", input["query"])
        {input, new_state}
        """
      }),

      # ── n3: Fetch Data (http_request) ──
      node("n3", "http_request", {510, 200}, %{
        "name" => "Fetch Data",
        "method" => "GET",
        "url" => "https://httpbin.org/anything?q={{state.query}}",
        "timeout_ms" => 10_000,
        "max_retries" => 1,
        "expected_status" => [200]
      }),

      # ── n4: Extract Response ──
      node("n4", "elixir_code", {740, 200}, %{
        "name" => "Extract Response",
        "code" => ~S"""
        http_resp = state["http_response"]
        body = http_resp[:body] || http_resp["body"] || %{}

        url = body["url"] || ""
        method = body["method"] || ""

        new_state = state
          |> Map.put("http_status", http_resp[:status] || http_resp["status"] || 0)
          |> Map.put("response_url", url)
          |> Map.put("method", method)

        {input, new_state}
        """
      }),

      # ── n5: End ──
      node("n5", "end", {970, 200}, %{
        "name" => "End",
        "response_schema" => [
          field("http_status", "integer", true),
          field("response_url", "string", true),
          field("method", "string", true)
        ],
        "response_mapping" => [
          mapping("http_status"),
          mapping("response_url"),
          mapping("method")
        ]
      })
    ]
  end
end
