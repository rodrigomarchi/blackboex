defmodule Blackboex.Telemetry.EventsTest do
  use ExUnit.Case, async: true

  @moduletag :unit
  @moduletag :capture_log

  alias Blackboex.Telemetry.Events

  setup do
    test_pid = self()
    handler_id = "test-handler-#{System.unique_integer([:positive])}"

    on_exit(fn ->
      :telemetry.detach(handler_id)
    end)

    %{test_pid: test_pid, handler_id: handler_id}
  end

  describe "emit_api_request/1" do
    test "emits [:blackboex, :api, :request] event with correct data", ctx do
      :telemetry.attach(
        ctx.handler_id,
        [:blackboex, :api, :request],
        fn event, measurements, metadata, _config ->
          send(ctx.test_pid, {:telemetry, event, measurements, metadata})
        end,
        nil
      )

      Events.emit_api_request(%{
        duration_ms: 42,
        api_id: "api-123",
        method: "GET",
        status_code: 200
      })

      assert_receive {:telemetry, [:blackboex, :api, :request], measurements, metadata}
      assert measurements.duration == 42
      assert metadata.api_id == "api-123"
      assert metadata.method == "GET"
      assert metadata.status == 200
    end
  end

  describe "emit_llm_call/1" do
    test "emits [:blackboex, :llm, :call] event with tokens", ctx do
      :telemetry.attach(
        ctx.handler_id,
        [:blackboex, :llm, :call],
        fn event, measurements, metadata, _config ->
          send(ctx.test_pid, {:telemetry, event, measurements, metadata})
        end,
        nil
      )

      Events.emit_llm_call(%{
        duration_ms: 1500,
        input_tokens: 100,
        output_tokens: 200,
        provider: "anthropic",
        model: "claude-sonnet-5-6"
      })

      assert_receive {:telemetry, [:blackboex, :llm, :call], measurements, metadata}
      assert measurements.duration == 1500
      assert measurements.input_tokens == 100
      assert measurements.output_tokens == 200
      assert metadata.provider == "anthropic"
      assert metadata.model == "claude-sonnet-5-6"
    end

    test "defaults missing tokens to 0", ctx do
      :telemetry.attach(
        ctx.handler_id,
        [:blackboex, :llm, :call],
        fn _event, measurements, _metadata, _config ->
          send(ctx.test_pid, {:telemetry_measurements, measurements})
        end,
        nil
      )

      Events.emit_llm_call(%{duration_ms: 100, provider: "openai", model: "gpt-4"})

      assert_receive {:telemetry_measurements, measurements}
      assert measurements.input_tokens == 0
      assert measurements.output_tokens == 0
    end
  end

  describe "emit_compile/1" do
    test "emits [:blackboex, :codegen, :compile] event", ctx do
      :telemetry.attach(
        ctx.handler_id,
        [:blackboex, :codegen, :compile],
        fn event, measurements, metadata, _config ->
          send(ctx.test_pid, {:telemetry, event, measurements, metadata})
        end,
        nil
      )

      Events.emit_compile(%{duration_ms: 50, api_id: "api-456", success: true})

      assert_receive {:telemetry, [:blackboex, :codegen, :compile], measurements, metadata}
      assert measurements.duration == 50
      assert metadata.api_id == "api-456"
      assert metadata.success == true
    end
  end

  describe "emit_sandbox_execute/1" do
    test "emits [:blackboex, :sandbox, :execute] event", ctx do
      :telemetry.attach(
        ctx.handler_id,
        [:blackboex, :sandbox, :execute],
        fn event, measurements, metadata, _config ->
          send(ctx.test_pid, {:telemetry, event, measurements, metadata})
        end,
        nil
      )

      Events.emit_sandbox_execute(%{duration_ms: 200, api_id: "api-789"})

      assert_receive {:telemetry, [:blackboex, :sandbox, :execute], measurements, metadata}
      assert measurements.duration == 200
      assert metadata.api_id == "api-789"
    end
  end

  describe "emit_policy_denied/1" do
    test "emits [:blackboex, :policy, :denied] with action and user_id", ctx do
      :telemetry.attach(
        ctx.handler_id,
        [:blackboex, :policy, :denied],
        fn event, measurements, metadata, _config ->
          send(ctx.test_pid, {:telemetry, event, measurements, metadata})
        end,
        nil
      )

      Events.emit_policy_denied(%{action: :create_api, user_id: "user-99"})

      assert_receive {:telemetry, [:blackboex, :policy, :denied], measurements, metadata}
      assert measurements.count == 1
      assert metadata.action == :create_api
      assert metadata.user_id == "user-99"
    end
  end

  describe "emit_rate_limit_rejected/1" do
    test "emits [:blackboex, :rate_limit, :rejected] with type and key", ctx do
      :telemetry.attach(
        ctx.handler_id,
        [:blackboex, :rate_limit, :rejected],
        fn event, measurements, metadata, _config ->
          send(ctx.test_pid, {:telemetry, event, measurements, metadata})
        end,
        nil
      )

      Events.emit_rate_limit_rejected(%{type: :api_invocation, key: "api-key-123"})

      assert_receive {:telemetry, [:blackboex, :rate_limit, :rejected], measurements, metadata}
      assert measurements.count == 1
      assert metadata.type == :api_invocation
      assert metadata.key == "api-key-123"
    end
  end

  describe "emit_pool_saturation/1" do
    test "emits [:blackboex, :ecto, :pool_saturation] with queue_time_ms", ctx do
      :telemetry.attach(
        ctx.handler_id,
        [:blackboex, :ecto, :pool_saturation],
        fn event, measurements, metadata, _config ->
          send(ctx.test_pid, {:telemetry, event, measurements, metadata})
        end,
        nil
      )

      Events.emit_pool_saturation(%{queue_time_ms: 250})

      assert_receive {:telemetry, [:blackboex, :ecto, :pool_saturation], measurements, metadata}
      assert measurements.queue_time_ms == 250
      assert metadata == %{}
    end
  end

  describe "safe_execute resilience" do
    test "does not crash caller when handler raises", ctx do
      :telemetry.attach(
        ctx.handler_id,
        [:blackboex, :api, :request],
        fn _event, _measurements, _metadata, _config ->
          raise "handler crash"
        end,
        nil
      )

      # Should not raise — safe_execute catches the error
      assert :ok =
               Events.emit_api_request(%{
                 duration_ms: 10,
                 api_id: "api-safe",
                 method: "GET",
                 status_code: 200
               })
    end
  end
end
