defmodule E2E.Phase.WebhookIdempotent do
  import E2E.Helpers

  def run(user, org) do
    IO.puts(cyan("\n▸ Phase 21: Webhook Idempotent"))
    flow = create_and_activate_template("webhook_idempotent", "E2E Idempotent", user, org)
    event = %{"event_id" => new_id(), "event_type" => "order.created"}

    [
      run_test("Idempotent: new → processed", fn ->
        {:ok, resp} = webhook_post(flow, event)
        assert_status!(resp, 200)
        output = resp.body["output"]
        assert_eq!(output["is_duplicate"], false, "is_duplicate")
        assert_contains!(output["processing_result"], "order.created", "processing_result")
        :ok
      end),
      run_test("Idempotent: the same again → ack", fn ->
        {:ok, resp} = webhook_post(flow, event)
        assert_status!(resp, 200)
        assert_eq!(resp.body["output"]["is_duplicate"], true, "is_duplicate")
        :ok
      end),
      run_test("Idempotent: missing event_id → 422", fn ->
        {:ok, resp} = webhook_post(flow, %{"event_type" => "test"})
        assert_status!(resp, 422)
        :ok
      end)
    ]
  end

  def stress_scenarios do
    [
      %{
        name: "new event",
        input: fn -> %{"event_id" => new_id(), "event_type" => "order.created"} end,
        verify: fn resp ->
          output = resp.body["output"]

          if resp.status == 200 and is_binary(output["processing_result"]) do
            :ok
          else
            {:error, "expected processing_result present, got #{inspect(output)}"}
          end
        end
      },
      %{
        name: "missing event_id",
        input: %{"event_type" => "test"},
        verify: fn resp ->
          if resp.status == 422, do: :ok, else: {:error, "expected 422, got #{resp.status}"}
        end
      }
    ]
  end

  defp new_id, do: "evt-#{System.os_time(:microsecond)}-#{:rand.uniform(999_999)}"
end
