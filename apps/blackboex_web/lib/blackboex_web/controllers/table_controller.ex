defmodule BlackboexWeb.TableController do
  @moduledoc "Downloads a table of the project as a CSV file, a part at a time."
  use BlackboexWeb, :controller

  alias Blackboex.Tables

  @spec export(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def export(conn, %{"id" => id}) do
    scope = conn.assigns.current_scope

    case Tables.get(scope.project.id, id) do
      nil -> conn |> put_status(404) |> put_view(html: BlackboexWeb.ErrorHTML) |> render(:"404")
      table -> send_table(conn, table)
    end
  end

  defp send_table(conn, table) do
    conn =
      conn
      |> put_resp_content_type("text/csv")
      |> put_resp_header("content-disposition", ~s(attachment; filename="#{table.slug}.csv"))
      |> send_chunked(200)

    # When the browser gives up, the rest goes nowhere
    Tables.export_csv(table, conn, fn part, conn ->
      case chunk(conn, part) do
        {:ok, conn} -> conn
        {:error, _closed} -> conn
      end
    end)
  end
end
