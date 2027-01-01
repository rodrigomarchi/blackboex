defmodule Blackboex.CodeGen.DiffEngine do
  @moduledoc """
  Computes line-level diffs and applies search/replace edits.
  """

  @spec compute_diff(String.t(), String.t()) :: [{:eq | :ins | :del, [String.t()]}]
  def compute_diff(old_code, new_code) do
    old_lines = String.split(old_code, "\n")
    new_lines = String.split(new_code, "\n")
    List.myers_difference(old_lines, new_lines)
  end

  @spec format_diff_summary([{:eq | :ins | :del, [String.t()]}]) :: String.t()
  def format_diff_summary(diff) do
    {added, removed} =
      Enum.reduce(diff, {0, 0}, fn
        {:ins, lines}, {a, r} -> {a + length(lines), r}
        {:del, lines}, {a, r} -> {a, r + length(lines)}
        {:eq, _lines}, acc -> acc
      end)

    parts =
      []
      |> then(fn acc -> if added > 0, do: ["#{added} added" | acc], else: acc end)
      |> then(fn acc -> if removed > 0, do: ["#{removed} removed" | acc], else: acc end)
      |> Enum.reverse()

    case parts do
      [] -> "no changes"
      _ -> Enum.join(parts, ", ")
    end
  end

  @doc """
  Applies SEARCH/REPLACE blocks to code. The SEARCH text must be in the code as it is, or as whole
  lines that are only different in the spaces at their end.
  """
  @spec apply_search_replace(String.t(), [
          %{required(:search) => String.t(), required(:replace) => String.t()}
        ]) :: {:ok, String.t()} | {:error, :search_not_found, String.t()}
  def apply_search_replace(code, blocks) do
    Enum.reduce_while(blocks, {:ok, code}, fn %{search: search, replace: replace}, {:ok, code} ->
      case replace(code, search, replace) do
        nil -> {:halt, {:error, :search_not_found, search}}
        code -> {:cont, {:ok, code}}
      end
    end)
  end

  defp replace(code, search, replace) do
    cond do
      String.trim(search) == "" -> nil
      String.contains?(code, search) -> String.replace(code, search, replace, global: false)
      true -> replace_lines(code, search, replace)
    end
  end

  defp replace_lines(code, search, replace) do
    lines = String.split(code, "\n")
    wanted = search |> String.split("\n") |> Enum.map(&String.trim_trailing/1)
    count = length(wanted)

    start =
      lines
      |> Enum.map(&String.trim_trailing/1)
      |> Enum.chunk_every(count, 1, :discard)
      |> Enum.find_index(&(&1 == wanted))

    if start do
      {before, rest} = Enum.split(lines, start)
      Enum.join(before ++ [replace] ++ Enum.drop(rest, count), "\n")
    end
  end
end
