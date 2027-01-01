defmodule Blackboex.LLM.PromptSanitizer do
  @moduledoc """
  Shared sanitization for untrusted text interpolated into LLM prompts.

  It caps text before interpolation and neutralizes markdown fence openers at
  line starts so user-controlled content cannot escape wrapper code blocks.
  """

  @default_max_chars 30_000
  @truncation_marker "\n\n[truncated by size]"
  @zwsp "\u200B"

  @doc """
  Returns prompt-safe text.

  Non-binary input becomes an empty string. Binary input is capped by
  `:max_chars` and any line-start triple backtick or triple tilde fence is
  prefixed with a zero-width space.
  """
  @spec sanitize(term(), keyword()) :: String.t()
  def sanitize(value, opts \\ [])

  def sanitize(value, opts) when is_binary(value) and is_list(opts) do
    value
    |> cap(max_chars(opts), truncation_marker(opts))
    |> neutralize_fence_openers()
  end

  def sanitize(_value, _opts), do: ""

  @max_content 200_000

  @doc """
  Whether the model can read a whole content. What it must give back is never cut: the end would
  be lost in the answer, and nobody would see it.
  """
  @spec check_size(String.t()) :: :ok | {:error, String.t()}
  def check_size(content) do
    size = String.length(content)

    if size <= @max_content do
      :ok
    else
      {:error,
       "This is too long for the AI: it has #{size} characters, and the limit is #{@max_content}. " <>
         "Divide it in smaller parts"}
    end
  end

  @doc """
  A content that the model changes, whole and exactly as it is. The fence is longer than any other
  inside it, so the content cannot end the block. `char` is a backtick or a tilde.
  """
  @spec block(String.t() | nil, String.t(), String.t()) :: String.t()
  def block(content, language, char \\ "`") do
    content = content || ""

    longest =
      ~r/#{char}+/
      |> Regex.scan(content)
      |> Enum.map(fn [run] -> String.length(run) end)
      |> Enum.max(fn -> 0 end)

    fence = String.duplicate(char, max(longest + 1, 3))
    "#{fence}#{language}\n#{content}\n#{fence}"
  end

  @doc "Takes out what `sanitize/2` puts before the fences, from an answer that repeats them."
  @spec restore(String.t()) :: String.t()
  def restore(text), do: String.replace(text, ~r/\x{200B}(?=`{3,}|~{3,})/u, "")

  defp max_chars(opts) do
    case Keyword.get(opts, :max_chars, @default_max_chars) do
      max when is_integer(max) and max >= 0 -> max
      _ -> @default_max_chars
    end
  end

  defp truncation_marker(opts) do
    case Keyword.get(opts, :truncation, :marker) do
      :ellipsis -> "..."
      _ -> @truncation_marker
    end
  end

  defp cap(text, max_chars, marker) do
    if String.length(text) > max_chars do
      String.slice(text, 0, max_chars) <> marker
    else
      text
    end
  end

  defp neutralize_fence_openers(text) do
    String.replace(text, ~r/^([ \t]*)(`{3,}|~{3,})/m, "\\1" <> @zwsp <> "\\2")
  end
end
