defmodule Blackboex.LLM.OperationTest do
  use Blackboex.DataCase, async: false

  @moduletag :unit
  @moduletag :capture_log

  alias Blackboex.LLM
  alias Blackboex.LLM.CircuitBreaker
  alias Blackboex.LLM.RateLimiter
  alias Blackboex.LLM.Usage

  setup :create_user_and_org

  setup do
    provider = :"operation_test_#{System.unique_integer([:positive])}"
    CircuitBreaker.reset(provider)
    on_exit(fn -> CircuitBreaker.reset(provider) end)
    %{provider: provider}
  end

  describe "generate_text/2" do
    test "records circuit success and persists usage with cost", ctx do
      for _ <- 1..4 do
        CircuitBreaker.record_failure(ctx.provider)
      end

      drain_circuit()
      assert CircuitBreaker.get_state(ctx.provider) == :closed

      assert {:ok, result} =
               LLM.generate_text(
                 "hello",
                 operation_opts(ctx,
                   client: __MODULE__.SuccessTextClient,
                   operation: "unit_text_success"
                 )
               )

      assert result.content == "generated"
      assert result.input_tokens == 12
      assert result.output_tokens == 34
      assert result.cost_cents == 7

      drain_circuit()
      CircuitBreaker.record_failure(ctx.provider)
      drain_circuit()

      assert CircuitBreaker.get_state(ctx.provider) == :closed

      usage = Repo.get_by!(Usage, operation: "unit_text_success", project_id: ctx.project.id)
      assert usage.provider == Atom.to_string(ctx.provider)
      assert usage.model == "unit-model"
      assert usage.input_tokens == 12
      assert usage.output_tokens == 34
      assert usage.cost_cents == 7
      assert usage.user_id == ctx.user.id
      assert usage.organization_id == ctx.org.id
    end

    test "emits LLM telemetry for successful wrapper calls", ctx do
      test_pid = self()
      handler_id = "llm-operation-telemetry-#{System.unique_integer([:positive])}"

      :telemetry.attach(
        handler_id,
        [:blackboex, :llm, :call],
        fn event, measurements, metadata, _config ->
          send(test_pid, {:llm_telemetry, event, measurements, metadata})
        end,
        nil
      )

      on_exit(fn -> :telemetry.detach(handler_id) end)

      assert {:ok, _result} =
               LLM.generate_text(
                 "hello",
                 operation_opts(ctx,
                   client: __MODULE__.SuccessTextClient,
                   operation: "unit_text_telemetry"
                 )
               )

      assert_receive {:llm_telemetry, [:blackboex, :llm, :call], measurements, metadata}
      assert measurements.input_tokens == 12
      assert measurements.output_tokens == 34
      assert is_integer(measurements.duration)
      assert Map.get(measurements, :cache_read_tokens, 0) == 0
      assert Map.get(measurements, :cache_write_tokens, 0) == 0
      assert metadata.provider == Atom.to_string(ctx.provider)
      assert metadata.model == "unit-model"
    end

    test "surfaces provider prompt-cache token counts on telemetry", ctx do
      test_pid = self()
      handler_id = "llm-operation-cache-#{System.unique_integer([:positive])}"

      :telemetry.attach(
        handler_id,
        [:blackboex, :llm, :call],
        fn event, measurements, metadata, _config ->
          send(test_pid, {:llm_telemetry, event, measurements, metadata})
        end,
        nil
      )

      on_exit(fn -> :telemetry.detach(handler_id) end)

      assert {:ok, _result} =
               LLM.generate_text(
                 "hello",
                 operation_opts(ctx,
                   client: __MODULE__.CacheTextClient,
                   operation: "unit_text_cache"
                 )
               )

      assert_receive {:llm_telemetry, [:blackboex, :llm, :call], measurements, _metadata}
      assert measurements.cache_read_tokens == 900
      assert measurements.cache_write_tokens == 100
    end

    test "records circuit failure when the provider call fails", ctx do
      for _ <- 1..5 do
        assert {:error, :timeout} =
                 LLM.generate_text(
                   "hello",
                   operation_opts(ctx,
                     client: __MODULE__.FailingTextClient,
                     operation: "unit_text_failure"
                   )
                 )
      end

      drain_circuit()

      assert CircuitBreaker.get_state(ctx.provider) == :open
      assert Repo.get_by(Usage, operation: "unit_text_failure", project_id: ctx.project.id) == nil
    end

    test "blocks before calling the provider when the circuit is open", ctx do
      for _ <- 1..5 do
        CircuitBreaker.record_failure(ctx.provider)
      end

      drain_circuit()
      assert CircuitBreaker.get_state(ctx.provider) == :open

      assert {:error, :llm_circuit_open} =
               LLM.generate_text(
                 "hello",
                 operation_opts(ctx,
                   client: __MODULE__.UnexpectedTextClient,
                   operation: "unit_text_circuit_open"
                 )
               )

      assert Repo.get_by(Usage, operation: "unit_text_circuit_open", project_id: ctx.project.id) ==
               nil
    end

    test "blocks before calling the provider when aggregate rate-limited", ctx do
      for _ <- 1..10 do
        assert :ok = RateLimiter.check_rate(to_string(ctx.user.id), ctx.org.plan)
      end

      assert {:error, :rate_limited} =
               LLM.generate_text(
                 "hello",
                 operation_opts(ctx,
                   client: __MODULE__.UnexpectedTextClient,
                   operation: "unit_text_rate_limited"
                 )
               )

      assert CircuitBreaker.get_state(ctx.provider) == :closed

      assert Repo.get_by(Usage, operation: "unit_text_rate_limited", project_id: ctx.project.id) ==
               nil
    end
  end

  describe "stream_text/2" do
    test "streams tokens through callback and persists usage with cost", ctx do
      Application.put_env(:blackboex, :llm_stream_client, __MODULE__.SuccessStreamClient)
      on_exit(fn -> Application.delete_env(:blackboex, :llm_stream_client) end)

      parent = self()
      callback = fn token -> send(parent, {:stream_token, token}) end

      assert {:ok, result} =
               LLM.stream_text(
                 "hello",
                 operation_opts(ctx,
                   operation: "unit_stream_success",
                   token_callback: callback
                 )
               )

      assert result.content == "streamed text"
      assert result.input_tokens == 21
      assert result.output_tokens == 13
      assert result.cost_cents == 5
      assert_received {:stream_token, "streamed "}
      assert_received {:stream_token, "text"}

      usage = Repo.get_by!(Usage, operation: "unit_stream_success", project_id: ctx.project.id)
      assert usage.input_tokens == 21
      assert usage.output_tokens == 13
      assert usage.cost_cents == 5
    end
  end

  describe "generate_object/3" do
    test "persists usage and returns structured object payload", ctx do
      Application.put_env(:blackboex, :llm_object_client, __MODULE__.SuccessObjectClient)
      on_exit(fn -> Application.delete_env(:blackboex, :llm_object_client) end)

      schema = [title: [type: :string, required: true]]

      assert {:ok, result} =
               LLM.generate_object(
                 [%{role: :user, content: "plan"}],
                 schema,
                 operation_opts(ctx, operation: "unit_object_success")
               )

      assert result.object == %{"title" => "Structured plan", "tasks" => []}
      assert result.input_tokens == 50
      assert result.output_tokens == 25
      assert result.cost_cents == 3

      usage = Repo.get_by!(Usage, operation: "unit_object_success", project_id: ctx.project.id)
      assert usage.input_tokens == 50
      assert usage.output_tokens == 25
      assert usage.cost_cents == 3
    end
  end

  defmodule SuccessTextClient do
    @behaviour Blackboex.LLM.ClientBehaviour

    @impl true
    def generate_text(_prompt, _opts) do
      {:ok,
       %{
         content: "generated",
         usage: %{input_tokens: 12, output_tokens: 34, cost_cents: 7}
       }}
    end

    @impl true
    def stream_text(_prompt, _opts), do: {:ok, ["generated"]}
  end

  defmodule CacheTextClient do
    @behaviour Blackboex.LLM.ClientBehaviour

    @impl true
    def generate_text(_prompt, _opts) do
      {:ok,
       %{
         content: "generated",
         # Mirrors the real ReqLLM Anthropic usage shape, which carries BOTH the
         # normalized `cached_tokens` and the raw `*_input_tokens` spellings.
         usage: %{
           input_tokens: 12,
           output_tokens: 34,
           cost_cents: 7,
           cached_tokens: 900,
           cache_read_input_tokens: 900,
           cache_creation_input_tokens: 100
         }
       }}
    end

    @impl true
    def stream_text(_prompt, _opts), do: {:ok, ["generated"]}
  end

  defmodule FailingTextClient do
    @behaviour Blackboex.LLM.ClientBehaviour

    @impl true
    def generate_text(_prompt, _opts), do: {:error, :timeout}

    @impl true
    def stream_text(_prompt, _opts), do: {:error, :timeout}
  end

  defmodule UnexpectedTextClient do
    @behaviour Blackboex.LLM.ClientBehaviour

    @impl true
    def generate_text(_prompt, _opts), do: raise("provider should not be called")

    @impl true
    def stream_text(_prompt, _opts), do: raise("provider should not be called")
  end

  defmodule SuccessObjectClient do
    def generate_object(_model, _messages, _schema, _opts) do
      {:ok,
       %{
         object: %{"title" => "Structured plan", "tasks" => []},
         usage: %{"input_tokens" => 50, "output_tokens" => 25, "total_cost" => 0.03}
       }}
    end
  end

  defmodule SuccessStreamClient do
    alias ReqLLM.StreamChunk
    alias ReqLLM.StreamResponse
    alias ReqLLM.StreamResponse.MetadataHandle

    def stream_text(_prompt, _opts) do
      {:ok, metadata_handle} =
        MetadataHandle.start_link(fn ->
          %{usage: %{input_tokens: 21, output_tokens: 13, cost_cents: 5}}
        end)

      stream =
        [
          StreamChunk.text("streamed "),
          StreamChunk.text("text")
        ]

      {:ok,
       %StreamResponse{
         stream: stream,
         metadata_handle: metadata_handle,
         cancel: fn -> :ok end,
         model: nil,
         context: nil
       }}
    end
  end

  defp operation_opts(ctx, extra) do
    Keyword.merge(
      [
        project_id: ctx.project.id,
        organization_id: ctx.org.id,
        user_id: ctx.user.id,
        plan: ctx.org.plan,
        provider: ctx.provider,
        model: "unit-model"
      ],
      extra
    )
  end

  defp drain_circuit, do: Process.sleep(20)
end
