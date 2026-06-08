defmodule Blackboex.Agents.Adapters.PlaygroundTest do
  @moduledoc """
  Tests the Playground adapter's pure streaming fence parser (relocated from the
  old `PlaygroundAgent.StreamManager`). Feeds tokens through
  `parse_stream_chunk/2` + `flush_stream/1` and asserts the emitted `:code`
  deltas — no PubSub, fully deterministic.
  """
  use ExUnit.Case, async: true

  alias Blackboex.Agents.Adapters.Playground

  defp emitted_code(tokens) do
    {msgs, state} =
      Enum.reduce(tokens, {[], Playground.initial_stream_state()}, fn tok, {acc, st} ->
        {ms, st2} = Playground.parse_stream_chunk(st, tok)
        {acc ++ ms, st2}
      end)

    {flush_msgs, _} = Playground.flush_stream(state)

    (msgs ++ flush_msgs)
    |> Enum.map(fn %{kind: :code, delta: delta} -> delta end)
    |> Enum.join()
  end

  test "emits nothing before an opening fence" do
    assert emitted_code(["Here is some prose ", "without any fence at all."]) == ""
  end

  test "emits only the code inside an ```elixir fence" do
    code =
      emitted_code([
        "Here is the code:\n",
        "```elixir\n",
        "IO.puts(:ok)\n",
        "```\n",
        "Summary: done"
      ])

    assert code == "IO.puts(:ok)\n"
    refute code =~ "Summary"
    refute code =~ "```"
    refute code =~ "Here is"
  end

  test "stops emitting once the closing fence arrives" do
    code =
      emitted_code([
        "```elixir\n",
        "line1\n",
        "line2\n",
        "```\n",
        "trailing prose that must be ignored"
      ])

    assert code == "line1\nline2\n"
    refute code =~ "trailing"
  end

  test "handles a generic ``` fence (no language tag)" do
    assert emitted_code(["```\n", "x = 1\n", "```"]) == "x = 1\n"
  end

  test "reassembles code split across many small tokens" do
    tokens = ["``", "`el", "ixir\n", "def ", "f(x)", ", do:", " x", "\n```"]
    assert emitted_code(tokens) == "def f(x), do: x\n"
  end

  test "fresh initial state does not leak between parses" do
    assert emitted_code(["```elixir\n", "a\n", "```"]) == "a\n"
    assert emitted_code(["no fence here"]) == ""
  end
end
