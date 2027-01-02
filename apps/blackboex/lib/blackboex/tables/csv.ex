defmodule Blackboex.Tables.Csv do
  @moduledoc """
  Tables as CSV files, with the names of the columns in the first line.

  `Blackboex.Csv` puts a `'` before a text that a spreadsheet would run, and an import takes it out.
  """

  alias Blackboex.Csv
  alias Blackboex.Tables.Column
  alias Blackboex.Tables.DataTable
  alias Blackboex.Tables.Row

  @escaped ~r/\A'(?=[=+\-@\t\r])/

  @spec header(DataTable.t()) :: iodata()
  def header(table), do: Csv.line(Enum.map(table.columns, & &1.name))

  @spec row(DataTable.t(), Row.t()) :: iodata()
  def row(table, row), do: Csv.line(Enum.map(table.columns, &value(row.data[&1.name])))

  @doc """
  Reads a file. Each row is a map of the columns to texts, with its line in a spreadsheet. The first
  line has the names, also as people see them: `Item code` is `item_code`. The separator can be a comma,
  a semicolon or a tab.
  """
  @spec parse(DataTable.t(), binary()) :: {:ok, [{pos_integer(), map()}]} | {:error, String.t()}
  def parse(table, content) do
    content = String.replace_prefix(content, "\uFEFF", "")

    if String.valid?(content) do
      with {:ok, [names | lines]} <- lines(content, separator(content)),
           columns = Enum.map(names, &Column.name/1),
           :ok <- check_names(names, columns, Enum.map(table.columns, & &1.name)) do
        {:ok,
         for(
           {line, at} <- Enum.with_index(lines, 2),
           line != [""],
           do: {at, to_map(columns, line)}
         )}
      else
        {:ok, []} -> {:error, "the file is empty"}
        {:error, message} -> {:error, message}
      end
    else
      {:error, "the file is not a text in UTF-8"}
    end
  end

  # ── Private ──────────────────────────────────────────────────

  defp value(%{"file_id" => _id, "name" => name}), do: name
  defp value(value), do: value

  defp check_names(names, columns, known) do
    unknown = for {name, column} <- Enum.zip(names, columns), column not in known, do: name

    cond do
      Enum.any?(names, &(String.trim(&1) == "")) ->
        {:error, "a column of the file has no name"}

      unknown != [] ->
        {:error, "the table has no column #{Enum.join(unknown, ", ")}"}

      columns != Enum.uniq(columns) ->
        {:error, "the file has two columns with the same name"}

      true ->
        :ok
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
