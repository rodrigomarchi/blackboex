defmodule BlackboexWeb.TableController do
  @moduledoc "Downloads the rows that the screen shows as a CSV file, a part at a time."
  use BlackboexWeb, :controller

  alias Blackboex.Tables
  alias BlackboexWeb.CsvDownload
  alias BlackboexWeb.TableView

  @spec export(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def export(conn, %{"id" => id} = params) do
    with %{} = table <- Tables.get(conn.assigns.current_scope.project.id, id),
         view = TableView.read(params, table),
         {:ok, query} <-
           Tables.export_query(table, [sort: view.sort] ++ TableView.conditions(view)) do
      CsvDownload.send(conn, table.slug, &Tables.export_csv(table, query, &1, &2))
    else
      _not_found_or_wrong ->
        conn |> put_status(404) |> put_view(html: BlackboexWeb.ErrorHTML) |> render(:"404")
    end
  end
end
