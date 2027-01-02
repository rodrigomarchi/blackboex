defmodule Blackboex.Agents.UserPrompt do
  @moduledoc """
  The parts that the user message of every agent has: the conversation so far, the current
  content and the request. All of them come from people, so the model gets them as data.
  """

  alias Blackboex.LLM.PromptFragments
  alias Blackboex.LLM.PromptSanitizer

  # A plan that a person approved has to be whole
  @max_history_chars 2_000
  # The Engine limits what a person writes. The rest is what the agent adds: a plan, or what failed
  @max_request_chars 200_000

  @type turn :: %{role: String.t(), content: String.t()}

  @doc """
  Builds the message. `:history` has the previous turns, oldest first, and `:current` is the
  content that the agent edits. The language comes after the request: far from it, in the system prompt,
  models forget it.
  """
  @spec build(String.t(), history: [turn()], current: String.t() | nil) :: String.t()
  def build(request, opts \\ []) do
    """
    #{history(opts[:history] || [])}#{opts[:current]}User request:
    #{request(request)}
    Write in the language of that request everything that a person reads: your words, the texts that the result shows,
    and in code the comments and the names of variables and functions. Only when you change something that has texts in another language, its new texts
    follow that one.
    """
  end

  @doc """
  The block with the content that the agent edits, for `build/2`. It is always whole: check it
  before with `PromptSanitizer.check_size/1`.
  """
  @spec current(String.t(), String.t(), String.t(), String.t() | nil) :: String.t()
  def current(label, char, language, content),
    do: "Current #{label}:\n#{PromptSanitizer.block(content, language, char)}\n\n"

  defp history(turns) do
    case Enum.flat_map(turns, &turn/1) do
      [] ->
        ""

      lines ->
        data =
          lines
          |> Enum.join("\n")
          |> PromptFragments.untrusted_data_wrapper("conversation history")

        "Conversation history (previous messages):\n" <> data <> "\n"
    end
  end

  defp turn(%{role: "user", content: content}), do: ["- User: #{shorten(content)}"]
  defp turn(%{role: "assistant", content: content}), do: ["- Assistant: #{shorten(content)}"]
  defp turn(_other), do: []

  defp shorten(text),
    do: PromptSanitizer.sanitize(text, max_chars: @max_history_chars, truncation: :ellipsis)

  defp request(text) do
    text
    |> PromptSanitizer.sanitize(max_chars: @max_request_chars)
    |> PromptFragments.untrusted_data_wrapper("user request")
  end
end
