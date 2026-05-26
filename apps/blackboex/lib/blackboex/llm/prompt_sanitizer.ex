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
