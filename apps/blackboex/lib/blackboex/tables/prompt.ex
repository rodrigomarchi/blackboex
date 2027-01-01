defmodule Blackboex.Tables.Prompt do
  @moduledoc "The tables of a project, as the agents read them."

  alias Blackboex.LLM.PromptSanitizer
  alias Blackboex.Tables.DataTable

  @doc "The tables with their columns, or an empty text when there is none."
  @spec describe([DataTable.t()]) :: String.t()
  def describe([]), do: ""

  def describe(tables) do
    """
    Tables of the project:
    (A list of rows comes with the newest first, unless it is sorted by a column. A row does not say when it was made.)
    #{Enum.map_join(tables, "\n", &table/1)}

    """
  end

  defp table(table) do
    "- #{PromptSanitizer.sanitize(table.name)} (slug \"#{table.slug}\", table_id #{table.id}): " <>
      Enum.map_join(table.columns, ", ", &column/1) <> about(table.description)
  end

  defp about(text) when text in [nil, ""], do: ""
  defp about(text), do: ". What it has: #{PromptSanitizer.sanitize(text, max_chars: 500)}"

  defp column(column) do
    options = Enum.map_join(column.options, " | ", &PromptSanitizer.sanitize/1)
    type = if options == "", do: column.type, else: "one of: #{options}"
    rules = for {rule, true} <- [required: column.required, unique: column.unique], do: "#{rule}"
    "#{column.name} (#{Enum.join([type | rules], ", ")})"
  end
end
