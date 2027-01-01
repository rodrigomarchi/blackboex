defmodule Blackboex.LLM.OperationTest do
  use Blackboex.DataCase, async: false

  @moduletag :unit
  @moduletag :capture_log

  alias Blackboex.LLM
  alias Blackboex.LLM.CircuitBreaker
  alias Blackboex.LLM.Usage

  setup :create_user_and_org

  setup do
    provider = :"operation_test_#{System.unique_integer([:positive])}"
    %{provider: provider}
  end

  describe "every call" do
    test "records circuit success and persists usage with cost", ctx do
      for _ <- 1..4 do
        CircuitBreaker.record_failure({ctx.project.id, ctx.provider})
      end

      drain_circuit()
      assert CircuitBreaker.get_state({ctx.project.id, ctx.provider}) == :closed

      assert {:ok, result} =
               LLM.stream_text(
                 "hello",
                 operation_opts(ctx,
                   client: __MODULE__.SuccessTextClient,
                   operation: "unit_text_success"
                 )
               )

      assert result.content == "generated"
      assert result.input_tokens == 12
      assert result.output_tokens == 34
      assert result.cost_micros == 70_000

      drain_circuit()
      CircuitBreaker.record_failure({ctx.project.id, ctx.provider})
      drain_circuit()

      assert CircuitBreaker.get_state({ctx.project.id, ctx.provider}) == :closed

      usage = Repo.get_by!(Usage, operation: "unit_text_success", project_id: ctx.project.id)
      assert usage.provider == Atom.to_string(ctx.provider)
      assert usage.model == "unit-model"
      assert usage.input_tokens == 12
      assert usage.output_tokens == 34
      assert usage.cost_micros == 70_000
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
               LLM.stream_text(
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
               LLM.stream_text(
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
                 LLM.stream_text(
                   "hello",
                   operation_opts(ctx,
                     client: __MODULE__.FailingTextClient,
                     operation: "unit_text_failure"
                   )
                 )
      end

      drain_circuit()

      assert CircuitBreaker.get_state({ctx.project.id, ctx.provider}) == :open

      # Nobody knows what they cost, so they are in the usage with their error
      failed = Repo.all(where(Usage, operation: "unit_text_failure", project_id: ^ctx.project.id))
      assert length(failed) == 5
      assert Enum.all?(failed, &(&1.error == "timeout"))
    end

    test "blocks before calling the provider when the circuit is open", ctx do
      for _ <- 1..5 do
        CircuitBreaker.record_failure({ctx.project.id, ctx.provider})
      end

      drain_circuit()
      assert CircuitBreaker.get_state({ctx.project.id, ctx.provider}) == :open

      assert {:error, :llm_circuit_open} =
               LLM.stream_text(
                 "hello",
                 operation_opts(ctx,
                   client: __MODULE__.UnexpectedTextClient,
                   operation: "unit_text_circuit_open"
                 )
               )

      assert Repo.get_by(Usage, operation: "unit_text_circuit_open", project_id: ctx.project.id) ==
               nil
    end

    test "does not cap how many generations a user can run", ctx do
      for _ <- 1..15 do
        assert {:ok, _result} =
                 LLM.stream_text(
                   "hello",
                   operation_opts(ctx, client: __MODULE__.SuccessTextClient)
                 )
      end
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
      assert result.cost_micros == 50_000
      assert_received {:stream_token, "streamed "}
      assert_received {:stream_token, "text"}

      usage = Repo.get_by!(Usage, operation: "unit_stream_success", project_id: ctx.project.id)
      assert usage.input_tokens == 21
      assert usage.output_tokens == 13
      assert usage.cost_micros == 50_000
    end
  end

  describe "generate_object/3" do
    # Answers like the Messages API and gives the body of the request to the test
    defp claude(ctx, stop_reason) do
      integration = llm_integration_fixture(%{project: ctx.project, model: "claude-opus-5-6"})
      test = self()

      plug = fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        send(test, {:request, Jason.decode!(body)})

        Req.Test.json(conn, %{
          id: "msg_1",
          type: "message",
          role: "assistant",
          model: "claude-opus-5-6",
          content: [%{type: "text", text: ~s({"title": "Plan"})}],
          stop_reason: stop_reason,
          usage: %{input_tokens: 10, output_tokens: 5}
        })
      end

      LLM.generate_object([ReqLLM.Context.user("plan")], [title: [type: :string, required: true]],
        organization_id: ctx.org.id,
        project_id: ctx.project.id,
        integration_id: integration.id,
        operation: "unit_claude",
        req_http_options: [plug: plug]
      )
    end

    test "asks Claude without a tool that it must call, and with room to think", ctx do
      assert {:ok, %{object: %{"title" => "Plan"}}} = claude(ctx, "end_turn")
      assert_received {:request, request}
      refute Map.has_key?(request, "tools")
      refute Map.has_key?(request, "tool_choice")
      assert request["max_tokens"] == 16_000

      assert %{"type" => "json_schema", "schema" => %{"additionalProperties" => false}} =
               request["output_config"]["format"]
    end

    test "costs the price of the catalog when the library does not know which one applies", ctx do
      # No region and no speed in the answer, and the price of Claude depends on them
      assert {:ok, %{cost_micros: 140}} = claude(ctx, "end_turn")
    end

    test "counts the tokens of the cache also when the provider gives them apart", ctx do
      usage = %{input_tokens: 100, output_tokens: 0, cached_tokens: 1_000}

      for {extra, cost} <- [{%{input_includes_cached: false}, 600}, {%{}, 200}] do
        # Claude Opus 5.6 costs $4 for a million, and $0.20 from the cache
        client = fn _model, _messages, _schema, _options ->
          {:ok, %{object: %{}, usage: Map.merge(usage, extra)}}
        end

        options = [
          object_client: client,
          provider: :anthropic,
          model: "anthropic:claude-opus-5-6"
        ]

        assert {:ok, %{cost_micros: ^cost}} =
                 LLM.generate_object([], [], operation_opts(ctx, options))
      end
    end

    test "an answer that Claude could not fit in the schema is an error", ctx do
      assert {:error, :answer_incomplete} = claude(ctx, "schema_enforcement_failed")

      assert %{output_tokens: 5, error: "answer_incomplete"} =
               Repo.get_by!(Usage, operation: "unit_claude")
    end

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
      assert result.cost_micros == 30_000

      usage = Repo.get_by!(Usage, operation: "unit_object_success", project_id: ctx.project.id)
      assert usage.input_tokens == 50
      assert usage.output_tokens == 25
      assert usage.cost_micros == 30_000
    end
  end

  test "a call that nobody asked for has no person, and what a person spent stays", ctx do
    options = [
      operation: "x",
      client: __MODULE__.SuccessTextClient,
      provider: :anthropic,
      model: "m"
    ]

    scope = [organization_id: ctx.org.id, project_id: ctx.project.id]
    {:ok, alone} = LLM.stream_text("Hi", scope ++ options)
    {:ok, asked} = LLM.stream_text("Hi", [user_id: ctx.user.id] ++ scope ++ options)
    Repo.delete!(ctx.user)

    for %{usage_id: id} <- [alone, asked],
        do: assert(%{user_id: nil, cost_micros: 70_000} = Repo.get(Usage, id))
  end

  defmodule SuccessTextClient do
    def stream_text(_prompt, _opts) do
      {:ok,
       %{
         content: "generated",
         usage: %{input_tokens: 12, output_tokens: 34, total_cost: 0.07}
       }}
    end
  end

  defmodule CacheTextClient do
    def stream_text(_prompt, _opts) do
      {:ok,
       %{
         content: "generated",
         # Mirrors the real ReqLLM Anthropic usage shape, which carries BOTH the
         # normalized `cached_tokens` and the raw `*_input_tokens` spellings.
         usage: %{
           input_tokens: 12,
           output_tokens: 34,
           cost_micros: 70_000,
           cached_tokens: 900,
           cache_read_input_tokens: 900,
           cache_creation_input_tokens: 100
         }
       }}
    end
  end

  defmodule FailingTextClient do
    def stream_text(_prompt, _opts), do: {:error, :timeout}
  end

  defmodule UnexpectedTextClient do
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
    def stream_text(_prompt, _opts) do
      usage = %{input_tokens: 21, output_tokens: 13, total_cost: 0.05}
      {:ok, Blackboex.LlmFixtures.stream_response_fixture(["streamed ", "text"], usage)}
    end
  end

  defp operation_opts(ctx, extra) do
    Keyword.merge(
      [
        project_id: ctx.project.id,
        organization_id: ctx.org.id,
        user_id: ctx.user.id,
        provider: ctx.provider,
        model: "unit-model"
      ],
      extra
    )
  end

  defp drain_circuit, do: Process.sleep(20)
end
