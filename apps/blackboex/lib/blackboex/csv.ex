defmodule Blackboex.Csv do
  @moduledoc """
  Writes CSV files.

  A spreadsheet runs a text that starts with `=`, `+`, `-` or `@`, so these get a `'` before.
  """

  alias Blackboex.Repo

  @formula ~r/\A[=+\-@\t\r]/
  @batch 500

  @spec line([term()]) :: iodata()
  def line(values),
    do: [values |> Enum.map(&(&1 |> text() |> quote_text())) |> Enum.intersperse(","), "\r\n"]

  @doc """
  Gives a file to `fun`, a part at a time: first the header, then the lines that `to_lines` makes
  of some rows of the query. The rows never are all in memory.
  """
  @spec export(Ecto.Queryable.t(), iodata(), ([struct()] -> iodata()), acc, (iodata(), acc -> acc)) ::
          acc
        when acc: term()
  def export(query, header, to_lines, acc, fun) do
    {:ok, acc} =
      Repo.transaction(
        fn ->
          query
          |> Repo.stream(max_rows: @batch)
          |> Stream.chunk_every(@batch)
          |> Stream.map(to_lines)
          |> Enum.reduce(fun.(header, acc), fun)
        end,
        timeout: :infinity
      )

    acc
  end

  defp quote_text(text) do
    if String.contains?(text, [",", ";", "\"", "\n", "\r", "\t"]),
      do: [?", String.replace(text, "\"", "\"\""), ?"],
      else: text
  end

  defp text(nil), do: ""
  defp text(value) when is_map(value) or is_list(value), do: Jason.encode!(value)
  defp text(value) when not is_binary(value), do: to_string(value)
  defp text(value), do: if(value =~ @formula, do: "'" <> value, else: value)
end
