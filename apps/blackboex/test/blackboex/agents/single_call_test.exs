defmodule Blackboex.Agents.SingleCallTest do
  use Blackboex.DataCase, async: true

  import Mox

  @moduletag :integration

  alias Blackboex.Agents.SingleCall
  alias Blackboex.LLM.ClientMock

  @answer %{content: "answer", usage: %{input_tokens: 3, output_tokens: 5}}

  setup :create_user_and_org

  defp run(ctx, opts \\ []) do
    owner = [
      project_id: ctx.project.id,
      organization_id: ctx.org.id,
      user_id: ctx.user.id,
      provider: :stub,
      model: "stub:model"
    ]

    SingleCall.run("test", "system", "prompt", [client: ClientMock] ++ owner ++ opts)
  end

  test "without a token callback, waits for the whole answer", ctx do
    expect(ClientMock, :generate_text, fn "prompt", opts ->
      assert opts[:system] == "system"
      {:ok, @answer}
    end)

    assert {:ok, "answer", %{input_tokens: 3, output_tokens: 5}} = run(ctx)
  end

  test "sends each token to the callback", ctx do
    test = self()

    expect(ClientMock, :stream_text, fn "prompt", _opts ->
      {:ok, stream_response_fixture("one two", %{input_tokens: 1, output_tokens: 2})}
    end)

    callback = fn token ->
      send(test, {:token, token})
      :ok
    end

    assert {:ok, "one two", _usage} = run(ctx, token_callback: callback)
    assert_received {:token, _token}
  end

  test "asks again without streaming when the stream raises", ctx do
    expect(ClientMock, :stream_text, fn _prompt, _opts -> raise "connection lost" end)
    expect(ClientMock, :generate_text, fn "prompt", _opts -> {:ok, @answer} end)

    assert {:ok, "answer", _usage} = run(ctx, token_callback: fn _token -> :ok end)
  end

  test "returns the error of the provider", ctx do
    expect(ClientMock, :generate_text, fn _prompt, _opts -> {:error, :timeout} end)

    assert {:error, _reason} = run(ctx)
  end
end
