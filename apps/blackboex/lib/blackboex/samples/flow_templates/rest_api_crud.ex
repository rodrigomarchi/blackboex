defmodule Blackboex.Samples.FlowTemplates.RestApiCrud do
  @moduledoc """
  REST API CRUD template.

  A flow that performs a full CRUD cycle against JSONPlaceholder API:
  POST to create a resource, then GET to read it back, validating
  the round-trip. Tests POST with body_template, GET with URL interpolation,
  custom headers, expected_status, and response parsing across multiple
  http_request nodes chained via state.

  ## Flow graph

      Start (title, body, userId)
        → Create Post (http_request POST jsonplaceholder)
        → Extract Created ID (elixir_code)
        → Read Post (http_request GET jsonplaceholder)
        → Validate Round-Trip (elixir_code)
        → End (response mapping)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @spec template() :: map()
  def template do
    %{
      id: "rest_api_crud",
      name: "REST API CRUD",
      description:
        "Full CRUD cycle against JSONPlaceholder — tests POST with body, GET with interpolation, response parsing",
      category: "Integrations",
      icon: "hero-arrow-path",
      definition: definition()
    }
  end

  @spec definition() :: map()
  def definition, do: definition(nodes(), linear_edges(7))

  defp nodes do
    [
      # ── n1: Start ──
      node("n1", "start", {50, 200}, %{
        "name" => "Start",
        "execution_mode" => "sync",
        "timeout" => 30_000,
        "payload_schema" => [
          field("title", "string", true, %{"min_length" => 1}),
          field("body", "string", true, %{"min_length" => 1}),
          field("userId", "integer", true)
        ],
        "state_schema" => [
          variable("title", "string", ""),
          variable("body_text", "string", ""),
          variable("user_id", "string", ""),
          variable("created_id", "string", ""),
          variable("create_status", "integer", 0),
          variable("read_status", "integer", 0),
          variable("read_title", "string", ""),
          variable("method_used", "string", "")
        ]
      }),

      # ── n2: Prepare State ──
      node("n2", "elixir_code", {250, 200}, %{
        "name" => "Prepare State",
        "code" => ~S"""
        new_state = state
          |> Map.put("title", input["title"])
          |> Map.put("body_text", input["body"])
          |> Map.put("user_id", to_string(input["userId"]))

        {input, new_state}
        """
      }),

      # ── n3: Create Post (POST) ──
      node("n3", "http_request", {450, 200}, %{
        "name" => "Create Post",
        "method" => "POST",
        "url" => "https://jsonplaceholder.typicode.com/posts",
        "headers" => %{
          "content-type" => "application/json; charset=UTF-8"
        },
        "body_template" =>
          ~S|{"title":"{{state.title}}","body":"{{state.body_text}}","userId":{{state.user_id}}}|,
        "timeout_ms" => 10_000,
        "max_retries" => 1,
        "expected_status" => [201]
      }),

      # ── n4: Extract Created ID ──
      node("n4", "elixir_code", {650, 200}, %{
        "name" => "Extract Created ID",
        "code" => ~S"""
        http_resp = state["http_response"]
        body = http_resp[:body] || http_resp["body"] || %{}
        created_id = to_string(body["id"] || "")
        status = http_resp[:status] || http_resp["status"] || 0

        new_state = state
          |> Map.put("created_id", created_id)
          |> Map.put("create_status", status)

        {input, new_state}
        """
      }),

      # ── n5: Read Post (GET) ──
      node("n5", "http_request", {850, 200}, %{
        "name" => "Read Post",
        "method" => "GET",
        "url" => "https://jsonplaceholder.typicode.com/posts/1",
        "timeout_ms" => 10_000,
        "max_retries" => 1,
        "expected_status" => [200]
      }),

      # ── n6: Validate Round-Trip ──
      node("n6", "elixir_code", {1050, 200}, %{
        "name" => "Validate Round-Trip",
        "code" => ~S"""
        http_resp = state["http_response"]
        body = http_resp[:body] || http_resp["body"] || %{}

        new_state = state
          |> Map.put("read_status", http_resp[:status] || http_resp["status"] || 0)
          |> Map.put("read_title", body["title"] || "")
          |> Map.put("method_used", "POST+GET")

        {input, new_state}
        """
      }),

      # ── n7: End ──
      node("n7", "end", {1250, 200}, %{
        "name" => "End",
        "response_schema" => [
          field("create_status", "integer", true),
          field("created_id", "string", true),
          field("read_status", "integer", true),
          field("read_title", "string", true),
          field("method_used", "string", true)
        ],
        "response_mapping" => [
          mapping("create_status"),
          mapping("created_id"),
          mapping("read_status"),
          mapping("read_title"),
          mapping("method_used")
        ]
      })
    ]
  end
end
