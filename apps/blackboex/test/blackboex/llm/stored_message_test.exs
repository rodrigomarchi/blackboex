defmodule Blackboex.LLM.StoredMessageTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.LLM.StoredMessage
  alias ReqLLM.Message.ReasoningDetails

  test "a message comes back exactly as it was" do
    call = ReqLLM.ToolCall.new("c1", "get", ~s({"a":1}))

    message = %{
      ReqLLM.Context.assistant("text", tool_calls: [call], metadata: %{response_id: "r1"})
      | reasoning_details: [%ReasoningDetails{provider: :anthropic, signature: "s"}]
    }

    assert {:ok, ^message} = StoredMessage.cast(message)
    assert {:ok, binary} = StoredMessage.dump(message)
    assert {:ok, ^message} = StoredMessage.load(binary)
  end

  test "does not create atoms" do
    name = "never_seen_#{System.unique_integer([:positive])}"
    # An external term with an atom that this VM does not know
    binary = <<131, 119, byte_size(name), name::binary>>
    assert_raise ArgumentError, fn -> StoredMessage.load(binary) end
  end

  test "refuses anything else" do
    assert StoredMessage.cast("text") == :error
    assert StoredMessage.dump(%{}) == :error
    assert StoredMessage.load(:erlang.term_to_binary(%{})) == :error
  end
end
