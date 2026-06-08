defmodule Blackboex.Agents.Adapters.FlowTest do
  @moduledoc """
  Tests the Flow adapter's pure streaming fence parser (relocated from the old
  `FlowAgent.StreamManager`). The 4-state machine emits `kind: :definition` for
  JSON inside a `~~~json` fence (edit mode) and `kind: :explain` for bare
  conversational prose (explain mode, after the 40-byte threshold, stripping a
  leading `Answer:`). Fully deterministic — no PubSub.
  """
  use ExUnit.Case, async: true

  alias Blackboex.Agents.Adapters.Flow

  defp run(tokens) do
    {msgs, state} =
      Enum.reduce(tokens, {[], Flow.initial_stream_state()}, fn tok, {acc, st} ->
        {ms, st2} = Flow.parse_stream_chunk(st, tok)
        {acc ++ ms, st2}
      end)

    {flush_msgs, _} = Flow.flush_stream(state)
    msgs ++ flush_msgs
  end

  defp joined(tokens, kind) do
    tokens
    |> run()
    |> Enum.filter(&(&1.kind == kind))
    |> Enum.map_join("", & &1.delta)
  end

  describe "edit mode (JSON fence → :definition)" do
    test "emits only the JSON inside a ~~~json fence" do
      definition =
        joined(
          [
            "Sure, here it is:\n",
            "~~~json\n",
            "{\"version\":\"1.0\",\n",
            "\"nodes\":[]}\n",
            "~~~\n",
            "Summary: built it"
          ],
          :definition
        )

      assert definition == "{\"version\":\"1.0\",\n\"nodes\":[]}\n"
      refute definition =~ "Summary"
      refute definition =~ "~~~"
      refute definition =~ "Sure"
    end

    test "stops emitting once the closing fence arrives" do
      definition = joined(["~~~json\n", "{\"a\":1}\n", "~~~\n", "trailing ignored"], :definition)
      assert definition == "{\"a\":1}\n"
      refute definition =~ "trailing"
    end

    test "reassembles JSON split across many small tokens" do
      # The emitted content includes the newline preceding the close fence.
      tokens = ["~~", "~js", "on\n", "{\"v\"", ":\"1", ".0\"}", "\n~~~"]
      assert joined(tokens, :definition) == "{\"v\":\"1.0\"}\n"
      assert joined(tokens, :explain) == ""
    end
  end

  describe "explain mode (bare prose → :explain)" do
    test "streams prose as explain once past the threshold, stripping Answer:" do
      explain =
        joined(
          [
            "Answer: This flow validates incoming ",
            "webhook events and routes them."
          ],
          :explain
        )

      assert explain =~ "This flow validates incoming webhook events"
      refute explain =~ "Answer:"
    end

    test "prose without an Answer: prefix still streams as explain" do
      explain = joined(["This is a long enough explanation to cross the threshold."], :explain)
      assert explain =~ "long enough explanation"
    end

    test "does not emit definition deltas for prose" do
      assert joined(
               ["A sufficiently long conversational answer with no JSON fence."],
               :definition
             ) ==
               ""
    end
  end

  test "fresh initial state does not leak between parses" do
    assert joined(["~~~json\n", "{\"x\":1}\n", "~~~"], :definition) == "{\"x\":1}\n"
    assert joined(["short"], :definition) == ""
    assert joined(["short"], :explain) == ""
  end
end
