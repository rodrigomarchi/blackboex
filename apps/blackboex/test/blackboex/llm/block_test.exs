defmodule Blackboex.LLM.BlockTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.LLM.Block
  alias Blackboex.LLM.PromptSanitizer

  @page [open: [{"~", ["markdown", "md", ""]}, {"`", ["markdown", "md"]}]]

  test "a page keeps its own blocks, with any fence" do
    page = "# A\n\n~~~js\nlet a\n~~~\n\n~~~\nplain\n~~~\n\n```elixir\n:ok\n```\n\nThe end"
    answer = "Here it is:\n~~~markdown\n#{page}\n~~~\n\nSummary: done"
    assert Block.extract(answer, @page) == {:ok, page}
  end

  test "the first block wins when the model writes two" do
    answer = "~~~markdown\none\n~~~\n\n~~~markdown\ntwo\n~~~"
    assert Block.extract(answer, @page) == {:ok, "one"}
    answer = "```elixir\n:one\n```\nand\n```elixir\n:two\n```\nand\n```json\n{}\n```"
    assert Block.code(answer) == {:ok, ":one"}
  end

  test "code ends where it is complete" do
    code = ~s'@doc """\nUse it:\n\n```\nrun(1)\n```\n"""\ndef run(a), do: a'
    assert Block.code("```elixir\n#{code}\n```\nSummary: x") == {:ok, code}
  end

  test "code that does not parse still comes back, for the compiler to say why" do
    assert Block.code("```elixir\ndef run(\n```\ntext") == {:ok, "def run("}
  end

  test "a block without its end is only good when it is complete" do
    assert Block.extract("~~~markdown\n# Half", @page) == {:error, :open_block}
    assert Block.code("```elixir\ndef run(a) do") == {:error, :open_block}
    assert Block.code("```elixir\ndef run(a), do: a") == {:ok, "def run(a), do: a"}
    assert Block.extract("only text", @page) == {:error, :no_block}
  end

  test "the character that protects the prompt does not stay in the content" do
    page = "Text\n\n```elixir\n:ok\n```"
    answer = "~~~markdown\n#{PromptSanitizer.sanitize(page)}\n~~~"
    assert answer =~ "\u200B"
    assert Block.extract(answer, @page) == {:ok, page}
  end
end
