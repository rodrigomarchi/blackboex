defmodule Blackboex.LLM.StreamHandlerTest do
  use Blackboex.DataCase, async: false

  import Mox

  @moduletag :unit

  alias Blackboex.LLM.StreamHandler
  alias Blackboex.LLM.Usage
  alias ReqLLM.StreamChunk
  alias ReqLLM.StreamResponse
  alias ReqLLM.StreamResponse.MetadataHandle

  setup :create_user_and_org

  # Build a StreamResponse with the given list of text tokens
  defp make_stream_response(tokens, usage \\ %{}) do
    chunks = Enum.map(tokens, &StreamChunk.text/1)
    stream = Stream.map(chunks, & &1)

    {:ok, metadata_handle} =
      MetadataHandle.start_link(fn -> %{finish_reason: :stop, usage: usage} end)

    %StreamResponse{
      stream: stream,
      metadata_handle: metadata_handle,
      cancel: fn -> :ok end,
      model: nil,
      context: nil
    }
  end

  # ---------------------------------------------------------------------------
  # start/3 — plain enumerable stream path
  # ---------------------------------------------------------------------------

  describe "start/3 — plain enumerable stream" do
    test "sends token events to the caller and records usage", ctx do
      tokens = ["Hello", " ", "World"]
      stream = Stream.map(tokens, &{:token, &1})

      Blackboex.LLM.ClientMock
      |> expect(:stream_text, fn _prompt, _opts ->
        {:ok, stream}
      end)

      caller = self()
      StreamHandler.start(caller, "test prompt", stream_opts(ctx, system: "test"))

      for token <- tokens do
        assert_receive {:llm_token, ^token}, 1000
      end

      assert_receive {:llm_done, result}, 1000
      assert result == "Hello World"

      usage = Repo.get_by!(Usage, operation: "stream_handler", project_id: ctx.project.id)
      assert usage.input_tokens == 0
      assert usage.output_tokens == 0
    end

    test "accumulates all tokens into the done message", ctx do
      tokens = ["one", "two", "three"]
      stream = Stream.map(tokens, &{:token, &1})

      Blackboex.LLM.ClientMock
      |> expect(:stream_text, fn _prompt, _opts -> {:ok, stream} end)

      StreamHandler.start(self(), "prompt", stream_opts(ctx))

      assert_receive {:llm_token, "one"}, 1000
      assert_receive {:llm_token, "two"}, 1000
      assert_receive {:llm_token, "three"}, 1000
      assert_receive {:llm_done, "onetwothree"}, 1000
    end

    test "sends done with empty string for empty stream", ctx do
      empty_stream = Stream.map([], & &1)

      Blackboex.LLM.ClientMock
      |> expect(:stream_text, fn _prompt, _opts -> {:ok, empty_stream} end)

      StreamHandler.start(self(), "prompt", stream_opts(ctx))

      assert_receive {:llm_done, ""}, 1000
    end

    @tag :capture_log
    test "sends error event on LLM failure", ctx do
      Blackboex.LLM.ClientMock
      |> expect(:stream_text, fn _prompt, _opts ->
        {:error, :api_error}
      end)

      caller = self()
      StreamHandler.start(caller, "test prompt", stream_opts(ctx))

      assert_receive {:llm_error, :api_error}, 1000
    end

    @tag :capture_log
    test "sends error event with complex error reason", ctx do
      Blackboex.LLM.ClientMock
      |> expect(:stream_text, fn _prompt, _opts ->
        {:error, %{status: 429, message: "rate limited"}}
      end)

      StreamHandler.start(self(), "prompt", stream_opts(ctx))

      assert_receive {:llm_error, :rate_limited}, 1000
    end

    test "passes prompt and opts to the client", ctx do
      stream = Stream.map(["ok"], &{:token, &1})

      Blackboex.LLM.ClientMock
      |> expect(:stream_text, fn prompt, opts ->
        assert prompt == "my prompt"
        assert opts[:system] == "you are helpful"
        {:ok, stream}
      end)

      StreamHandler.start(self(), "my prompt", stream_opts(ctx, system: "you are helpful"))

      assert_receive {:llm_done, _}, 1000
    end
  end

  # ---------------------------------------------------------------------------
  # start/3 — StreamResponse path
  # ---------------------------------------------------------------------------

  describe "start/3 — StreamResponse path" do
    test "sends token events from StreamResponse", ctx do
      tokens = ["Foo", " ", "Bar"]
      stream_response = make_stream_response(tokens)

      Blackboex.LLM.ClientMock
      |> expect(:stream_text, fn _prompt, _opts ->
        {:ok, stream_response}
      end)

      StreamHandler.start(self(), "prompt", stream_opts(ctx))

      assert_receive {:llm_token, "Foo"}, 1000
      assert_receive {:llm_token, " "}, 1000
      assert_receive {:llm_token, "Bar"}, 1000
      assert_receive {:llm_done, "Foo Bar"}, 1000
    end

    test "accumulates all tokens into the done message via StreamResponse", ctx do
      tokens = ["Hello", " ", "from", " ", "stream"]
      stream_response = make_stream_response(tokens)

      Blackboex.LLM.ClientMock
      |> expect(:stream_text, fn _prompt, _opts -> {:ok, stream_response} end)

      StreamHandler.start(self(), "prompt", stream_opts(ctx))

      Enum.each(tokens, fn token ->
        assert_receive {:llm_token, ^token}, 1000
      end)

      assert_receive {:llm_done, full}, 1000
      assert full == Enum.join(tokens)
    end

    test "sends done with empty string for StreamResponse with no content chunks", ctx do
      # Build a StreamResponse with only a meta chunk (no :content chunks)
      chunks = [StreamChunk.meta(%{finish_reason: "stop"})]
      stream = Stream.map(chunks, & &1)

      {:ok, metadata_handle} =
        MetadataHandle.start_link(fn -> %{} end)

      stream_response = %StreamResponse{
        stream: stream,
        metadata_handle: metadata_handle,
        cancel: fn -> :ok end,
        model: nil,
        context: nil
      }

      Blackboex.LLM.ClientMock
      |> expect(:stream_text, fn _prompt, _opts -> {:ok, stream_response} end)

      StreamHandler.start(self(), "prompt", stream_opts(ctx))

      # No :llm_token messages expected (meta chunk is filtered out)
      refute_receive {:llm_token, _}, 200
      assert_receive {:llm_done, ""}, 1000
    end

    test "StreamResponse with thinking chunks — thinking tokens are not forwarded", ctx do
      chunks = [
        StreamChunk.thinking("internal reasoning"),
        StreamChunk.text("actual answer")
      ]

      stream = Stream.map(chunks, & &1)

      {:ok, metadata_handle} =
        MetadataHandle.start_link(fn -> %{} end)

      stream_response = %StreamResponse{
        stream: stream,
        metadata_handle: metadata_handle,
        cancel: fn -> :ok end,
        model: nil,
        context: nil
      }

      Blackboex.LLM.ClientMock
      |> expect(:stream_text, fn _prompt, _opts -> {:ok, stream_response} end)

      StreamHandler.start(self(), "prompt", stream_opts(ctx))

      # Only the :content chunk yields an :llm_token
      assert_receive {:llm_token, "actual answer"}, 1000
      refute_receive {:llm_token, "internal reasoning"}, 200
      assert_receive {:llm_done, "actual answer"}, 1000
    end
  end

  # ---------------------------------------------------------------------------
  # start/3 — return value
  # ---------------------------------------------------------------------------

  describe "start/3 — return value" do
    test "returns {:ok, pid}", ctx do
      Blackboex.LLM.ClientMock
      |> expect(:stream_text, fn _prompt, _opts -> {:ok, []} end)

      assert {:ok, pid} = StreamHandler.start(self(), "prompt", stream_opts(ctx))
      assert is_pid(pid)
      # Wait for the async task to finish so Mox can verify the expectation
      assert_receive {:llm_done, _}, 1000
    end
  end

  defp stream_opts(ctx, extra \\ []) do
    Keyword.merge(
      [
        project_id: ctx.project.id,
        organization_id: ctx.org.id,
        user_id: ctx.user.id,
        client: Blackboex.LLM.ClientMock,
        provider: :mock,
        model: "mock:model"
      ],
      extra
    )
  end
end
