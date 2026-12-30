defmodule Blackboex.Agent.Pipeline.CodeParser do
  @moduledoc """
  Code extraction and parsing utilities for the code pipeline.
  """

  require Logger

  @spec extract_code(String.t()) :: String.t()
  def extract_code(response) do
    code =
      case Regex.run(~r/```(?:elixir)?\n(.*?)```/s, response) do
        [_, code] -> String.trim(code)
        nil -> String.trim(response)
      end

    # Validate the extracted text looks like Elixir code
    if code != "" and (String.contains?(code, "def ") or String.contains?(code, "defmodule")) do
      code
    else
      # Fallback: return as-is, let compiler catch the error downstream
      Logger.warning("LLM response may not contain valid code: #{String.slice(response, 0, 100)}")
      code
    end
  end

  # Detects if patched code is likely corrupted by checking
  # it still looks like valid Elixir and hasn't wildly changed in size.
  @spec code_looks_corrupted?(String.t(), String.t()) :: boolean()
  def code_looks_corrupted?(original, candidate) do
    orig_len = String.length(original)
    cand_len = String.length(candidate)
    has_code = String.contains?(candidate, "def ") or String.contains?(candidate, "defmodule")

    cond do
      # Candidate doesn't look like code at all
      not has_code -> true
      # Candidate shrank to less than 30% of original (likely lost code)
      orig_len > 100 and cand_len < orig_len * 0.3 -> true
      # Everything looks reasonable
      true -> false
    end
  end
end
