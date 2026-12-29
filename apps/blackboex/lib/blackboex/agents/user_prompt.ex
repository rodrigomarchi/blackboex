defmodule Blackboex.Agents.UserPrompt do
  @moduledoc """
  The parts that the user message of every agent has: the conversation so far, the current
  content and the request. All of them come from people, so the model gets them as data.
  """

  alias Blackboex.LLM.PromptFragments
  alias Blackboex.LLM.PromptSanitizer

  @max_history_chars 500
  @max_request_chars 10_000
  @max_current_chars 30_000

  @type turn :: %{role: String.t(), content: String.t()}

  @doc """
  Builds the message. `:history` has the previous turns, oldest first, and `:current` is the
  content that the agent edits.
  """
  @spec build(String.t(), history: [turn()], current: String.t() | nil) :: String.t()
  def build(request, opts \\ []) do
    """
    #{history(opts[:history] || [])}#{opts[:current]}User request:
    #{request(request)}
    """
  end

  @doc """
  The block with the content that the agent edits, for `build/2`. The start is kept when the
  content is too long.
  """
  @spec current(String.t(), String.t(), String.t(), String.t() | nil) :: String.t()
  def current(label, fence, language, content) do
    """
    Current #{label}:
    #{fence}#{language}
    #{PromptSanitizer.sanitize(content || "", max_chars: @max_current_chars)}
    #{fence}

    """
  end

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
