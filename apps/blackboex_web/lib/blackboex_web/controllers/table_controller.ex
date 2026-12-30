defmodule BlackboexWeb.TableController do
  @moduledoc "Downloads a table of the project as a CSV file, a part at a time."
  use BlackboexWeb, :controller

  alias Blackboex.Tables
  alias BlackboexWeb.CsvDownload

  @spec export(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def export(conn, %{"id" => id}) do
    scope = conn.assigns.current_scope

    case Tables.get(scope.project.id, id) do
      nil -> conn |> put_status(404) |> put_view(html: BlackboexWeb.ErrorHTML) |> render(:"404")
      table -> CsvDownload.send(conn, table.slug, &Tables.export_csv(table, &1, &2))
    end
  end
end
