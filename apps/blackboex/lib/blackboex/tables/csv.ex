defmodule Blackboex.Tables.Csv do
  @moduledoc """
  Tables as CSV files, with the names of the columns in the first line.

  A spreadsheet runs a text that starts with `=`, `+`, `-` or `@`. An export puts a `'` before
  these texts, and an import takes it out.
  """

  alias Blackboex.Tables.DataTable
  alias Blackboex.Tables.Row

  @formula ~r/\A[=+\-@\t\r]/
  @escaped ~r/\A'(?=[=+\-@\t\r])/

  @spec header(DataTable.t()) :: iodata()
  def header(table), do: line(Enum.map(table.columns, & &1.name))

  @spec row(DataTable.t(), Row.t()) :: iodata()
  def row(table, row), do: line(Enum.map(table.columns, &text(row.data[&1.name])))

  @doc """
  Reads a file. Each row is a map of the names in the first line to texts. The separator can be a
  comma, a semicolon or a tab.
  """
  @spec parse(binary()) :: {:ok, [map()]} | {:error, String.t()}
  def parse(content) do
    content = String.replace_prefix(content, "\uFEFF", "")

    if String.valid?(content) do
      with {:ok, [names | lines]} <- lines(content, separator(content)),
           :ok <- check_names(names) do
        names = Enum.map(names, &String.trim/1)
        {:ok, for(line <- lines, line != [""], do: to_map(names, line))}
      else
        {:ok, []} -> {:error, "the file is empty"}
        {:error, message} -> {:error, message}
      end
    else
      {:error, "the file is not a text in UTF-8"}
    end
  end

  # ── Private ──────────────────────────────────────────────────

  defp line(values), do: [values |> Enum.map(&quote_value/1) |> Enum.intersperse(","), "\r\n"]

  defp quote_value(value) do
    if String.contains?(value, [",", ";", "\"", "\n", "\r", "\t"]),
      do: [?", String.replace(value, "\"", "\"\""), ?"],
      else: value
  end

  defp text(nil), do: ""
  defp text(%{"file_id" => _id, "name" => name}), do: text(name)
  defp text(value) when is_map(value) or is_list(value), do: Jason.encode!(value)
  defp text(value) when not is_binary(value), do: to_string(value)
  defp text(value), do: if(value =~ @formula, do: "'" <> value, else: value)

  defp check_names(names) do
    cond do
      Enum.any?(names, &(String.trim(&1) == "")) -> {:error, "a column of the file has no name"}
      names != Enum.uniq(names) -> {:error, "the file has two columns with the same name"}
      true -> :ok
    end
  end

  defp separator(content) do
    first = content |> String.split(["\r", "\n"], parts: 2) |> hd()
    Enum.max_by([",", ";", "\t"], &(first |> String.split(&1) |> length()))
  end

  defp to_map(names, values) do
    names
    |> Enum.zip(values)
    |> Map.new(fn {name, value} -> {name, String.replace(value, @escaped, "")} end)
  end

  defp lines("", _separator), do: {:ok, []}
  defp lines(content, separator), do: value(content, separator, [], [], [])

  # `value` has the characters so far, `line` the values and `lines` the lines, all inverted
  defp value(<<?", rest::binary>>, separator, [], line, lines),
    do: quoted(rest, separator, [], line, lines)

  defp value("", _separator, value, line, lines), do: finish(value, line, lines)

  defp value("\r\n" <> rest, separator, value, line, lines),
    do: next(rest, separator, value, line, lines)

  defp value(<<end_of_line, rest::binary>>, separator, value, line, lines)
       when end_of_line in [?\n, ?\r],
       do: next(rest, separator, value, line, lines)

  defp value(<<separator, rest::binary>>, <<separator>> = same, value, line, lines),
    do: value(rest, same, [], [join(value) | line], lines)

  defp value(<<byte, rest::binary>>, separator, value, line, lines),
    do: value(rest, separator, [byte | value], line, lines)

  defp quoted("\"\"" <> rest, separator, value, line, lines),
    do: quoted(rest, separator, [?" | value], line, lines)

  defp quoted(<<?", rest::binary>>, separator, value, line, lines),
    do: value(rest, separator, value, line, lines)

  defp quoted("", _separator, _value, _line, _lines),
    do: {:error, "a value has quotes that never close"}

  defp quoted(<<byte, rest::binary>>, separator, value, line, lines),
    do: quoted(rest, separator, [byte | value], line, lines)

  defp next(rest, separator, value, line, lines),
    do: value(rest, separator, [], [], [full(value, line) | lines])

  defp finish([], [], lines), do: {:ok, Enum.reverse(lines)}
  defp finish(value, line, lines), do: {:ok, Enum.reverse([full(value, line) | lines])}

  defp full(value, line), do: Enum.reverse([join(value) | line])
  defp join(value), do: value |> Enum.reverse() |> IO.iodata_to_binary()
end
