defmodule Blackboex.Samples.FlowTemplates.BatchProcessor do
  @moduledoc """
  Batch Processor template.

  A real-world flow that fetches posts from a public REST API, then uses
  for_each to process each post — extracting titles and counting words.
  Finally aggregates the results into summary statistics.

  Exercises: http_request → response parsing → for_each over API data →
  body_code with business logic → accumulator → aggregation → response mapping.

  ## Flow graph

      Start (limit: integer)
        → Prepare (elixir_code — store limit in state)
        → Fetch Posts (http_request GET jsonplaceholder /posts)
        → Extract Posts (elixir_code — parse body, slice to limit)
        → Process Each Post (for_each — extract title + word count)
        → Aggregate (elixir_code — stats: total posts, avg words, longest title)
        → End (response mapping)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @spec template() :: map()
  def template do
    %{
      id: "batch_processor",
      name: "Batch Processor",
      description:
        "Fetches posts from a REST API, processes each with for_each — real-world iteration over HTTP data",
      category: "Data Processing",
      icon: "hero-queue-list",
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
          field("limit", "integer", false)
        ],
        "state_schema" => [
          variable("limit", "integer", 5),
          %{
            "name" => "posts",
            "type" => "array",
            "required" => false,
            "constraints" => %{"item_type" => "object"},
            "initial_value" => []
          },
          %{
            "name" => "processed",
            "type" => "array",
            "required" => false,
            "constraints" => %{"item_type" => "object"},
            "initial_value" => []
          },
          variable("total_posts", "integer", 0),
          variable("avg_words", "float", 0.0),
          variable("longest_title", "string", "")
        ]
      }),

      # ── n2: Prepare ──
      node("n2", "elixir_code", {230, 200}, %{
        "name" => "Prepare",
        "code" => ~S"""
        limit = input["limit"] || 5
        {input, Map.put(state, "limit", limit)}
        """
      }),

      # ── n3: Fetch Posts ──
      node("n3", "http_request", {410, 200}, %{
        "name" => "Fetch Posts",
        "method" => "GET",
        "url" => "https://jsonplaceholder.typicode.com/posts",
        "timeout_ms" => 10_000,
        "max_retries" => 1,
        "expected_status" => [200]
      }),

      # ── n4: Extract Posts ──
      node("n4", "elixir_code", {590, 200}, %{
        "name" => "Extract Posts",
        "code" => ~S"""
        http_resp = state["http_response"]
        body = http_resp[:body] || http_resp["body"] || []

        posts =
          body
          |> Enum.take(state["limit"])
          |> Enum.map(fn post ->
            %{
              "id" => post["id"],
              "title" => post["title"] || "",
              "body" => post["body"] || ""
            }
          end)

        {input, Map.put(state, "posts", posts)}
        """
      }),

      # ── n5: Process Each Post (for_each) ──
      node("n5", "for_each", {770, 200}, %{
        "name" => "Process Each Post",
        "source_expression" => ~S'Map.get(state, "posts", [])',
        "body_code" => ~S"""
        title = item["title"] || ""
        body_text = item["body"] || ""
        word_count = body_text |> String.split(~r/\s+/, trim: true) |> length()

        %{
          "id" => item["id"],
          "title" => title,
          "word_count" => word_count,
          "title_length" => String.length(title)
        }
        """,
        "item_variable" => "item",
        "accumulator" => "processed",
        "batch_size" => 10
      }),

      # ── n6: Aggregate ──
      node("n6", "elixir_code", {950, 200}, %{
        "name" => "Aggregate",
        "code" => ~S"""
        processed = state["processed"]
        total = length(processed)

        total_words = Enum.reduce(processed, 0, fn p, acc -> acc + p["word_count"] end)
        avg_words = if total > 0, do: Float.round(total_words / total, 1), else: 0.0

        longest =
          processed
          |> Enum.max_by(fn p -> p["title_length"] end, fn -> %{"title" => ""} end)
          |> Map.get("title", "")

        new_state = state
          |> Map.put("total_posts", total)
          |> Map.put("avg_words", avg_words)
          |> Map.put("longest_title", longest)

        {input, new_state}
        """
      }),

      # ── n7: End ──
      node("n7", "end", {1130, 200}, %{
        "name" => "End",
        "response_schema" => [
          field("total_posts", "integer", true),
          field("avg_words", "float", true),
          field("longest_title", "string", true)
        ],
        "response_mapping" => [
          mapping("total_posts"),
          mapping("avg_words"),
          mapping("longest_title")
        ]
      })
    ]
  end
end
