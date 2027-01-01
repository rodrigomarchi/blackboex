defmodule Blackboex.Agents.Adapters.PageTest do
  @moduledoc """
  Tests the Page adapter's pure streaming fence parser (relocated from the old
  `PageAgent.StreamManager`). Feeds tokens through `parse_stream_chunk/2` +
  `flush_stream/1` and asserts the emitted `:content` deltas — no PubSub, fully
  deterministic. Only markdown INSIDE the outer `~~~markdown` / ```` ``` ````
  fence is emitted; prose before and the trailing `Summary:` line are dropped.
  """
  use ExUnit.Case, async: true

  alias Blackboex.Agents.Adapters.Page

  defp emitted_content(tokens) do
    {msgs, state} =
      Enum.reduce(tokens, {[], Page.initial_stream_state()}, fn tok, {acc, st} ->
        {ms, st2} = Page.parse_stream_chunk(st, tok)
        {acc ++ ms, st2}
      end)

    {flush_msgs, _} = Page.flush_stream(state)

    (msgs ++ flush_msgs)
    |> Enum.map_join("", fn %{kind: :content, delta: delta} -> delta end)
  end

  test "emits nothing before an opening fence" do
    assert emitted_content(["Here is some prose ", "with no fence at all."]) == ""
  end

  test "emits only the markdown inside a ~~~markdown fence" do
    content =
      emitted_content([
        "Here is the content:\n",
        "~~~markdown\n",
        "# Title\n",
        "\n",
        "A paragraph.\n",
        "~~~\n",
        "Summary: done"
      ])

    assert content == "# Title\n\nA paragraph.\n"
    refute content =~ "Summary"
    refute content =~ "~~~"
    refute content =~ "Here is"
  end

  test "stops emitting once the closing fence arrives" do
    content =
      emitted_content([
        "~~~markdown\n",
        "line1\n",
        "line2\n",
        "~~~\n",
        "trailing prose that must be ignored"
      ])

    assert content == "line1\nline2\n"
    refute content =~ "trailing"
  end

  test "keeps streaming nested backtick code blocks inside a tilde markdown fence" do
    content =
      emitted_content([
        "~~~markdown\n",
        "Use this snippet:\n",
        "```elixir\n",
        ~s/IO.puts("hi")\n/,
        "```\n",
        "More text after the code block.\n",
        "~~~\n",
        "Summary: done"
      ])

    assert content ==
             "Use this snippet:\n```elixir\n" <>
               ~s/IO.puts("hi")\n/ <>
               "```\nMore text after the code block.\n"
  end

  test "handles a backtick ```markdown fence" do
    assert emitted_content(["```markdown\n", "hello world\n", "```"]) == "hello world\n"
  end

  test "reassembles content split across many small tokens" do
    tokens = ["~~", "~mark", "down\n", "# ", "Hi", " there", "\n", "~~~"]
    assert emitted_content(tokens) == "# Hi there\n"
  end

  test "an answer to a question is text of another kind, without its prefix" do
    {shown, state} = Page.parse_stream_chunk(Page.initial_stream_state(), "Answer: It is near")
    {rest, state} = Page.parse_stream_chunk(state, " the sea, with\n```bash\nls\n```\n")
    {last, _state} = Page.flush_stream(state)
    messages = shown ++ rest ++ last

    assert Enum.all?(messages, &(&1.kind == :explain))

    assert Enum.map_join(messages, & &1.delta) ==
             "It is near the sea, with\n```bash\nls\n```\n"
  end

  test "edits are not shown, also with blocks inside" do
    assert emitted_content([
             "<<<<",
             "<<< SEARCH\nold\n",
             "=======\n```bash\nls\n```\n",
             ">>>>>>> REPLACE\n"
           ]) == ""
  end

  test "fresh initial state does not leak between parses" do
    assert emitted_content(["~~~markdown\n", "a\n", "~~~"]) == "a\n"
    assert emitted_content(["no fence here"]) == ""
  end
end
