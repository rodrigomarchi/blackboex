defmodule Blackboex.Knowledge.Reader.Pdf do
  @moduledoc """
  The text of a PDF file, page by page.

  `Objects` finds what is in the file, `Font` says which letters each code is, and `Content` follows
  the drawing of a page and joins the letters in lines.
  """

  alias Blackboex.Knowledge.Reader.Pdf.Content
  alias Blackboex.Knowledge.Reader.Pdf.Objects
  alias Blackboex.Knowledge.Splitter

  # A page inside itself must end some time
  @max_depth 50

  @spec read(binary()) :: {:ok, [Splitter.part()]} | {:error, String.t()}
  def read(data) do
    file = Objects.load(data)

    cond do
      file.objects == %{} -> {:error, "It is not a PDF file that can be read."}
      file.protected? -> {:error, "It is protected. Save it without a password first."}
      true -> {:ok, file |> pages() |> Enum.with_index(1) |> Enum.map(&page(file, &1))}
    end
  end

  defp page(file, {page, number}), do: {number, Content.text(file, page)}

  # From the catalog, which has the order. Without one, as they are in the file
  defp pages(file) do
    root = Objects.get(file, file.root)

    case root && tree(file, root["Pages"], %{}, 0) do
      [_ | _] = pages -> pages
      _none -> for {_id, %{"Type" => {:name, "Page"}} = page} <- Enum.sort(file.objects), do: page
    end
  end

  defp tree(_file, _node, _inherited, depth) when depth > @max_depth, do: []

  defp tree(file, node, inherited, depth) do
    case Objects.get(file, node) do
      %{"Kids" => kids} = parent ->
        inherited = Map.merge(inherited, Map.take(parent, ["Resources"]))

        file
        |> Objects.get(kids)
        |> List.wrap()
        |> Enum.flat_map(&tree(file, &1, inherited, depth + 1))

      %{} = page ->
        [Map.merge(inherited, page)]

      _not_a_page ->
        []
    end
  end
end
