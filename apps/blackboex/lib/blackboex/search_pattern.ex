defmodule Blackboex.SearchPattern do
  @moduledoc "Patterns for `ilike` from what a person types."

  @doc "Matches text that contains the term. `%` and `_` in the term match only themselves."
  @spec contains(String.t()) :: String.t()
  def contains(term), do: "%" <> String.replace(term, ["\\", "%", "_"], &"\\#{&1}") <> "%"
end
