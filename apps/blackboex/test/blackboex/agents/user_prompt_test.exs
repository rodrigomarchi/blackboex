defmodule Blackboex.Agents.UserPromptTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.Agents.UserPrompt

  test "without history or content, has only the request" do
    prompt = UserPrompt.build("Add a title")

    assert String.starts_with?(prompt, "User request:")
    assert prompt =~ "Add a title"
  end

  test "asks for the language of the request, right after it" do
    prompt = UserPrompt.build("Add a title", current: "Current content:\n# Title\n")

    assert [_before, rule] = String.split(prompt, "Add a title")
    assert rule =~ "⟦END UNTRUSTED⟧\n\nWrite in the language of that request"
    assert rule =~ "the names of variables and functions"
  end

  test "has the history, then the current content, then the request" do
    prompt =
      UserPrompt.build("Now add a list",
        history: [
          %{role: "user", content: "Add a title"},
          %{role: "assistant", content: "Done"},
          %{role: "system", content: "not a turn"}
        ],
        current: UserPrompt.current("content", "~", "markdown", "# Title")
      )

    assert [history, rest] = String.split(prompt, "Current content:\n~~~markdown\n# Title\n~~~\n")
    assert history =~ "- User: Add a title\n- Assistant: Done"
    refute history =~ "not a turn"
    assert rest =~ "Now add a list"
  end

  test "shortens long turns" do
    long = String.duplicate("a", 5_000)
    prompt = UserPrompt.build("Go on", history: [%{role: "user", content: long}])

    refute prompt =~ long
    assert String.length(prompt) < 3_000
  end
end
