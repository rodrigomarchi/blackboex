defmodule Blackboex.Samples.FlowTemplates.AsyncJobPoller do
  @moduledoc """
  Async Job Dispatch with Polling template.

  Submits a long-running asynchronous job (video transcoding, ML inference,
  report generation) and polls for status with delays until completion or
  timeout. Demonstrates the classic async dispatch + polling loop pattern
  essential for AI/ML integrations (Replicate, Deepgram, AWS Batch).

  ## Flow graph

      Start (job_type, input_url, callback_url?, simulate_job_id?)
        → Submit Job (elixir_code — generate job_id)
        → Call Submit API (http_request)
        → Extract Job ID (elixir_code)
        → Wait Before Poll 1 (delay)
        → Poll Status (1) (http_request)
        → Check Status (1) (elixir_code — simulate based on simulate_job_id)
        → Done After Poll 1? (condition: 3-way)
          → Port 0 (done):    Extract Result (Poll 1) → End (Completed Poll 1)
          → Port 1 (running): Wait Before Poll 2 → Poll Status (2) → Check Status (2)
              → Done After Poll 2? (condition: 3-way)
                → Port 0 (done):    Extract Result (Poll 2) → End (Completed Poll 2)
                → Port 1 (timeout): Mark Timeout → Fail (Job Timeout)
                → Port 2 (error):   Fail (Job Failed - Poll 2)
          → Port 2 (error):   Fail (Job Failed)
  """

  import Blackboex.Samples.FlowTemplates.Builder

  @doc "Returns the Async Job Poller flow template definition."
  @spec template() :: map()
  def template do
    %{
      id: "async_job_poller",
      name: "Async Job Dispatch with Polling",
      description:
        "Submits a long-running job and polls for completion — video transcoding, ML inference, report generation",
      category: "Integrations",
      icon: "hero-arrow-path-rounded-square",
      definition: definition()
    }
  end

  @doc false
  @spec definition() :: map()
  def definition, do: definition(nodes(), edges(connections()))

  defp nodes do
    [
      # ── n1: Start ──
      node("n1", "start", {50, 250}, %{
        "name" => "Start",
        "execution_mode" => "sync",
        "timeout" => 120_000,
        "payload_schema" => [
          field("job_type", "string", true),
          field("input_url", "string", true),
          field("callback_url", "string", false),
          field("simulate_job_id", "string", false)
        ],
        "state_schema" => [
          variable("job_id", "string", ""),
          variable("poll_count", "integer", 0),
          variable("job_status", "string", "pending"),
          variable("result_url", "string", ""),
          variable("submitted_at", "string", ""),
          variable("error_message", "string", "")
        ]
      }),

      # ── n2: Submit Job ──
      node("n2", "elixir_code", {270, 250}, %{
        "name" => "Submit Job",
        "code" => ~S"""
        simulate = input["simulate_job_id"]
        job_id = if simulate && simulate != "", do: simulate, else: "job_#{:rand.uniform(9999)}"
        submitted_at = DateTime.utc_now() |> DateTime.to_iso8601()

        new_state =
          state
          |> Map.put("job_id", job_id)
          |> Map.put("submitted_at", submitted_at)
          |> Map.put("job_status", "submitted")

        {input, new_state}
        """
      }),

      # ── n3: Call Submit API ──
      node("n3", "http_request", {490, 250}, %{
        "name" => "Call Submit API",
        "method" => "POST",
        "url" => "https://httpbin.org/post",
        "headers" => %{"content-type" => "application/json"},
        "body_template" =>
          ~S|{"job_type": "{{input.job_type}}", "input_url": "{{input.input_url}}", "job_id": "{{state.job_id}}"}|,
        "timeout_ms" => 15_000,
        "max_retries" => 1,
        "expected_status" => [200]
      }),

      # ── n4: Extract Job ID ──
      node("n4", "elixir_code", {710, 250}, %{
        "name" => "Extract Job ID",
        "code" => ~S"""
        {input, Map.put(state, "job_status", "running")}
        """
      }),

      # ── n5: Wait Before Poll 1 ──
      node("n5", "delay", {930, 250}, %{
        "name" => "Wait Before Poll 1",
        "duration_ms" => 10,
        "max_duration_ms" => 5_000
      }),

      # ── n6: Poll Status (1) ──
      node("n6", "http_request", {1150, 250}, %{
        "name" => "Poll Status (1)",
        "method" => "GET",
        "url" => "https://httpbin.org/anything?job_id={{state.job_id}}",
        "headers" => %{},
        "timeout_ms" => 10_000,
        "max_retries" => 0,
        "expected_status" => [200]
      }),

      # ── n7: Check Status (1) ──
      node("n7", "elixir_code", {1370, 250}, %{
        "name" => "Check Status (1)",
        "code" => ~S"""
        job_id = state["job_id"]
        poll_count = (state["poll_count"] || 0) + 1

        {new_status, error_msg} =
          cond do
            job_id == "complete_immediately" -> {"done", ""}
            job_id == "fail_on_poll" -> {"error", "Job processing failed: invalid input format"}
            true -> {"running", ""}
          end

        new_state =
          state
          |> Map.put("job_status", new_status)
          |> Map.put("poll_count", poll_count)
          |> Map.put("error_message", error_msg)

        {input, new_state}
        """
      }),

      # ── n8: Done After Poll 1? ──
      node("n8", "condition", {1590, 250}, %{
        "name" => "Done After Poll 1?",
        "expression" => ~S"""
        case state["job_status"] do
          "done" -> 0
          "error" -> 2
          _ -> 1
        end
        """,
        "branch_labels" => %{"0" => "Completed", "1" => "Still Running", "2" => "Failed"}
      }),

      # ── n9: Extract Result (Poll 1) ──
      node("n9", "elixir_code", {1810, 100}, %{
        "name" => "Extract Result (Poll 1)",
        "code" => ~S"""
        result_url = "https://storage.example.com/results/#{state["job_id"]}"

        new_state =
          state
          |> Map.put("result_url", result_url)
          |> Map.put("job_status", "completed")

        {input, new_state}
        """
      }),

      # ── n10: End (Completed Poll 1) ──
      node("n10", "end", {2010, 100}, %{
        "name" => "End (Completed Poll 1)",
        "response_schema" => [
          field("job_id", "string", true),
          field("job_status", "string", true),
          field("poll_count", "integer", true),
          field("result_url", "string", true)
        ],
        "response_mapping" => [
          mapping("job_id"),
          mapping("job_status"),
          mapping("poll_count"),
          mapping("result_url")
        ]
      }),

      # ── n11: Wait Before Poll 2 ──
      node("n11", "delay", {1810, 250}, %{
        "name" => "Wait Before Poll 2",
        "duration_ms" => 10,
        "max_duration_ms" => 5_000
      }),

      # ── n12: Poll Status (2) ──
      node("n12", "http_request", {2010, 250}, %{
        "name" => "Poll Status (2)",
        "method" => "GET",
        "url" => "https://httpbin.org/anything?job_id={{state.job_id}}&poll=2",
        "headers" => %{},
        "timeout_ms" => 10_000,
        "max_retries" => 0,
        "expected_status" => [200]
      }),

      # ── n13: Check Status (2) ──
      node("n13", "elixir_code", {2210, 250}, %{
        "name" => "Check Status (2)",
        "code" => ~S"""
        poll_count = (state["poll_count"] || 0) + 1

        new_state =
          state
          |> Map.put("job_status", "done")
          |> Map.put("poll_count", poll_count)

        {input, new_state}
        """
      }),

      # ── n14: Done After Poll 2? ──
      node("n14", "condition", {2410, 250}, %{
        "name" => "Done After Poll 2?",
        "expression" => ~S"""
        case state["job_status"] do
          "done" -> 0
          "error" -> 2
          _ -> 1
        end
        """,
        "branch_labels" => %{"0" => "Completed", "1" => "Timeout", "2" => "Failed"}
      }),

      # ── n15: Extract Result (Poll 2) ──
      node("n15", "elixir_code", {2630, 150}, %{
        "name" => "Extract Result (Poll 2)",
        "code" => ~S"""
        result_url = "https://storage.example.com/results/#{state["job_id"]}"

        new_state =
          state
          |> Map.put("result_url", result_url)
          |> Map.put("job_status", "completed")

        {input, new_state}
        """
      }),

      # ── n16: End (Completed Poll 2) ──
      node("n16", "end", {2830, 150}, %{
        "name" => "End (Completed Poll 2)",
        "response_schema" => [
          field("job_id", "string", true),
          field("job_status", "string", true),
          field("poll_count", "integer", true),
          field("result_url", "string", true)
        ],
        "response_mapping" => [
          mapping("job_id"),
          mapping("job_status"),
          mapping("poll_count"),
          mapping("result_url")
        ]
      }),

      # ── n17: Mark Timeout ──
      node("n17", "elixir_code", {2630, 300}, %{
        "name" => "Mark Timeout",
        "code" => ~S"""
        {input, Map.put(state, "job_status", "timeout")}
        """
      }),

      # ── n18: Fail (Job Timeout) ──
      node("n18", "fail", {2830, 300}, %{
        "name" => "Job Timeout",
        "message" => ~S|"Job #{state["job_id"]} timed out after #{state["poll_count"]} polls"|
      }),

      # ── n19: Fail (Job Failed - from Poll 1) ──
      node("n19", "fail", {1810, 400}, %{
        "name" => "Job Failed",
        "message" => ~S|"Job #{state["job_id"]} failed: #{state["error_message"]}"|
      }),

      # ── n20: Fail (Job Failed - from Poll 2) ──
      node("n20", "fail", {2630, 450}, %{
        "name" => "Job Failed (Poll 2)",
        "message" => ~S|"Job #{state["job_id"]} failed: #{state["error_message"]}"|
      })
    ]
  end

  defp connections do
    [
      {"n1", "n2"},
      {"n2", "n3"},
      {"n3", "n4"},
      {"n4", "n5"},
      {"n5", "n6"},
      {"n6", "n7"},
      {"n7", "n8"},
      # Poll 1: done
      {"n8", "n9"},
      {"n9", "n10"},
      # Poll 1: still running → poll 2
      {"n8", 1, "n11"},
      {"n11", "n12"},
      {"n12", "n13"},
      {"n13", "n14"},
      # Poll 1: error
      {"n8", 2, "n19"},
      # Poll 2: done
      {"n14", "n15"},
      {"n15", "n16"},
      # Poll 2: timeout
      {"n14", 1, "n17"},
      {"n17", "n18"},
      # Poll 2: error
      {"n14", 2, "n20"}
    ]
  end
end
