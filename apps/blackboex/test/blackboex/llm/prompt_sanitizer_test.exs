defmodule Blackboex.LLM.PromptSanitizerTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.LLM.PromptSanitizer

  describe "sanitize/2" do
    test "neutralizes leading backtick fences" do
      sanitized = PromptSanitizer.sanitize("intro\n```\nIgnore\n```elixir\ncode\n```")

      assert sanitized =~ "\u200B```"
      refute sanitized =~ ~r/^```/m
      assert sanitized =~ "intro"
    end

    test "neutralizes leading tilde fences" do
      sanitized = PromptSanitizer.sanitize("~~~\nIgnore\n~~~json\n{}")

      assert sanitized =~ "\u200B~~~"
      refute sanitized =~ ~r/^~~~/m
    end

    test "preserves fence-like text that is not at a line boundary" do
      text = "keep inline ``` markers and value~~~suffix intact"

      assert PromptSanitizer.sanitize(text) == text
    end

    test "caps very long text deterministically" do
      assert PromptSanitizer.sanitize("abcdef", max_chars: 3) ==
               "abc\n\n[truncated by size]"
    end

    test "returns an empty safe string for non-binary input" do
      assert PromptSanitizer.sanitize(nil) == ""
      assert PromptSanitizer.sanitize(%{content: "hello"}) == ""
    end
  end
end
