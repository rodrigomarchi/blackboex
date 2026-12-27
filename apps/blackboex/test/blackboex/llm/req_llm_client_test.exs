defmodule Blackboex.LLM.ReqLLMClientTest do
  # async: false because we defensively clear the legacy `:req_llm`
  # Application env to guarantee the per-request `:api_key` path is the
  # only source of truth (there is no platform fallback).
  use ExUnit.Case, async: false

  @moduletag :unit

  alias Blackboex.LLM.Config
  alias Blackboex.LLM.ReqLLMClient

  setup do
    original = Application.get_env(:req_llm, :anthropic_api_key)
    Application.delete_env(:req_llm, :anthropic_api_key)

    on_exit(fn ->
      case original do
        nil -> Application.delete_env(:req_llm, :anthropic_api_key)
        val -> Application.put_env(:req_llm, :anthropic_api_key, val)
      end
    end)

    :ok
  end

  # ──────────────────────────────────────────────────────────────
  # Behaviour compliance
  # ──────────────────────────────────────────────────────────────

  describe "behaviour compliance" do
    test "implements ClientBehaviour" do
      behaviours =
        ReqLLMClient.__info__(:attributes)
        |> Keyword.get_values(:behaviour)
        |> List.flatten()

      assert Blackboex.LLM.ClientBehaviour in behaviours
    end

    test "exports generate_text/2" do
      Code.ensure_loaded!(ReqLLMClient)
      assert function_exported?(ReqLLMClient, :generate_text, 2)
    end

    test "exports stream_text/2" do
      Code.ensure_loaded!(ReqLLMClient)
      assert function_exported?(ReqLLMClient, :stream_text, 2)
    end
  end

  # ──────────────────────────────────────────────────────────────
  # API key resolution
  # ──────────────────────────────────────────────────────────────

  describe "generate_text/2 — api_key resolution" do
    test "returns {:error, :missing_api_key} when api_key opt is absent" do
      assert {:error, :missing_api_key} = ReqLLMClient.generate_text("hi", [])
    end

    test "returns {:error, :missing_api_key} when api_key opt is nil" do
      assert {:error, :missing_api_key} = ReqLLMClient.generate_text("hi", api_key: nil)
    end

    test "returns {:error, :missing_api_key} when api_key opt is empty string" do
      assert {:error, :missing_api_key} = ReqLLMClient.generate_text("hi", api_key: "")
    end

    test "proceeds past the missing_api_key guard when api_key opt is provided" do
      # With a syntactically-valid-but-fake key ReqLLM will attempt a real
      # request and fail at the transport layer, NOT at resolve_api_key.
      # This confirms the per-request key is consumed (no platform fallback).
      result = ReqLLMClient.generate_text("hi", api_key: "sk-per-request")
      refute match?({:error, :missing_api_key}, result)
    end
  end

  describe "stream_text/2 — api_key resolution" do
    test "returns {:error, :missing_api_key} when no key is provided" do
      assert {:error, :missing_api_key} = ReqLLMClient.stream_text("hi", [])
    end

    test "returns {:error, :missing_api_key} when api_key opt is nil" do
      assert {:error, :missing_api_key} = ReqLLMClient.stream_text("hi", api_key: nil)
    end
  end

  # ──────────────────────────────────────────────────────────────
  # Default model configuration
  # ──────────────────────────────────────────────────────────────

  describe "default model" do
    # Answers like the Messages API and reports the request body to the test
    defp api(content) do
      test = self()

      fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        send(test, {:request, Jason.decode!(body)})

        response = %{
          id: "msg_1",
          type: "message",
          role: "assistant",
          model: "claude-sonnet-5-6",
          content: [%{type: "text", text: content}],
          stop_reason: "end_turn",
          usage: %{input_tokens: 1_000_000, output_tokens: 100_000}
        }

        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(200, Jason.encode!(response))
      end
    end

    # The model answers 400 to sampling parameters, thinking budgets and forced tools
    defp assert_accepted(request) do
      assert request["model"] == "claude-sonnet-5-6"
      refute Map.has_key?(request, "temperature")
      refute Map.has_key?(request, "tool_choice")
      assert get_in(request, ["thinking", "type"]) in [nil, "adaptive"]
    end

    test "sends a text request that the model accepts and knows its price" do
      assert {:ok, %{content: "hello", usage: usage}} =
               ReqLLMClient.generate_text("hi",
                 api_key: "key",
                 req_http_options: [plug: api("hello")]
               )

      assert_received {:request, request}
      assert_accepted(request)
      assert_in_delta usage.total_cost, 3.0, 0.001
    end

    test "sends a structured request that the model accepts" do
      assert {:ok, response} =
               ReqLLM.generate_object(
                 Config.default_provider().model,
                 "hi",
                 [title: [type: :string, required: true]],
                 api_key: "key",
                 max_tokens: 100,
                 req_http_options: [plug: api(~s({"title": "Plan"}))]
               )

      assert ReqLLM.Response.object(response) == %{"title" => "Plan"}
      assert_received {:request, request}
      assert_accepted(request)
      assert request["output_config"]["format"]["type"] == "json_schema"
    end
  end

  # ──────────────────────────────────────────────────────────────
  # Note: full error-mapping tests (401 → :invalid_api_key, 429 →
  # :rate_limited) would require a mocked HTTP adapter; they're covered
  # indirectly via `map_error/1`'s pattern matches and by callers that
  # assert on the normalized atoms. Unit tests here verify the public
  # contract: no key → :missing_api_key, and opt precedence.
end
