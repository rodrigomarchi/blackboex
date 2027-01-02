defmodule BlackboexWeb.TableView do
  @moduledoc """
  What the address of a table shows: the search, the conditions, the order and the page. The screen
  and the file that it exports read the same address.
  """

  alias Blackboex.Tables
  alias Blackboex.Tables.DataTable
  alias BlackboexWeb.Components.Shared.Pager
  alias BlackboexWeb.Components.Tables.FilterRows
  alias Plug.Conn.Query

  @type t :: %{
          search: String.t(),
          filters: [map()],
          sort: {:asc | :desc, String.t()} | nil,
          page: pos_integer()
        }

  @doc "What a wrong parameter asks is not there."
  @spec read(map(), DataTable.t()) :: t()
  def read(params, table) do
    %{
      search: if(is_binary(params["q"]), do: params["q"], else: ""),
      filters: read_filters(params["filters"], table.columns),
      sort: read_sort(params["sort"]),
      page: Pager.read_page(params["page"])
    }
  end

  @doc "The options of `Tables.count_rows/2`. A condition that waits for its value does not count."
  @spec conditions(t()) :: keyword()
  def conditions(view),
    do: [search: view.search, filters: Enum.filter(view.filters, &FilterRows.complete?/1)]

  @doc "The address, with some changes. `open` is the panel at the side."
  @spec path(String.t(), t(), keyword()) :: String.t()
  def path(base, view, changes \\ []) do
    view = Map.merge(view, Map.new(changes))

    query =
      %{
        "q" => view.search,
        "filters" => view.filters |> Enum.with_index() |> Map.new(fn {f, i} -> {i, f} end),
        "sort" => write_sort(view.sort),
        "page" => if(view.page > 1, do: view.page),
        "open" => view[:open]
      }
      |> Map.reject(fn {_name, value} -> value in [nil, "", %{}] end)

    if query == %{}, do: base, else: "#{base}?#{Query.encode(query)}"
  end

  @doc "The order after a click in a column: up, down, and then as it was."
  @spec next_sort({:asc | :desc, String.t()} | nil, String.t()) ::
          {:asc | :desc, String.t()} | nil
  def next_sort({:asc, name}, name), do: {:desc, name}
  def next_sort({:desc, name}, name), do: nil
  def next_sort(_sort, name), do: {:asc, name}

  defp read_filters(%{} = params, columns) do
    filters =
      for {index, %{"column" => name} = filter} <- params,
          {position, ""} <- [Integer.parse(index)],
          Enum.any?(columns, &(&1.name == name)),
          filter["operator"] in Tables.operators(),
          do: {position, Map.take(filter, ~w(column operator value))}

    filters |> Enum.sort_by(&elem(&1, 0)) |> Enum.map(&elem(&1, 1))
  end

  defp read_filters(_none, _columns), do: []

  defp read_sort("-" <> name), do: {:desc, name}
  defp read_sort(name) when is_binary(name) and name != "", do: {:asc, name}
  defp read_sort(_none), do: nil

  defp write_sort({:desc, name}), do: "-" <> name
  defp write_sort({:asc, name}), do: name
  defp write_sort(nil), do: nil
end
