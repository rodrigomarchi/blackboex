defmodule Blackboex.Agents.FenceStreamTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.Agents.FenceStream

  @config %{
    kind: :code,
    open: ~r/(?:^|\n)(~{3,}|`{3,})(?:elixir)?\s*\n/,
    prose: %{kind: :explain, after_bytes: 40, prefix: ~r/^\s*Answer:\s*/}
  }

  defp stream(tokens, config \\ @config) do
    {messages, state} =
      Enum.flat_map_reduce(tokens, FenceStream.new(), &FenceStream.push(&2, &1, config))

    {last, _state} = FenceStream.flush(state, config)

    (messages ++ last)
    |> Enum.chunk_by(& &1.kind)
    |> Enum.map(fn [first | _] = chunk -> {first.kind, Enum.map_join(chunk, & &1.delta)} end)
  end

  test "sends only what is inside the block" do
    assert stream(["Here:\n", "~~~elixir\n", "x = 1\n", "~~~\n", "Summary: ok"]) ==
             [code: "x = 1\n"]
  end

  test "the whole answer can come in one token" do
    assert stream(["~~~\nx = 1\n~~~\nSummary: ok"]) == [code: "x = 1\n"]
    assert stream(["~~~\n~~~\nSummary: ok"]) == []
  end

  test "a longer fence ends with one that is as long" do
    assert stream(["~~~~elixir\n", "~~~\nx\n~~~\n", "~~~~\n", "Summary: ok"]) ==
             [code: "~~~\nx\n~~~\n"]
  end

  test "the other fence is content" do
    assert stream(["~~~\n", "```\nx\n```\n", "~~~"]) == [code: "```\nx\n```\n"]
  end

  test "content that begins like the fence does not end the block" do
    assert stream(["~~~\n~~~~ title\nx\n~~~\n"]) == [code: "~~~~ title\nx\n"]
  end

  test "a character split between two tokens arrives whole" do
    <<first::binary-size(1), rest::binary>> = "λ"
    tokens = ["~~~\n", "caf" <> first, rest <> "\n", "~~~"]

    assert stream(tokens) == [code: "cafλ\n"]
    assert Enum.all?(stream(tokens), fn {_kind, text} -> String.valid?(text) end)
  end

  test "a long answer without a block is prose, without its prefix" do
    answer = "Answer: this flow checks the order and then sends an email."
    tokens = answer |> String.graphemes() |> Enum.chunk_every(5) |> Enum.map(&Enum.join/1)

    assert stream(tokens) == [explain: String.replace_prefix(answer, "Answer: ", "")]
    assert stream(tokens, Map.delete(@config, :prose)) == []
  end
end
