defmodule BlackboexWeb.CsvDownload do
  @moduledoc "Sends a CSV file, a part at a time."

  import Plug.Conn

  @doc "`write` gets the conn and a function that sends a part and gives the next conn."
  @spec send(Plug.Conn.t(), String.t(), (Plug.Conn.t(), function() -> Plug.Conn.t())) ::
          Plug.Conn.t()
  def send(conn, name, write) do
    conn
    |> put_resp_content_type("text/csv")
    |> put_resp_header("content-disposition", ~s(attachment; filename="#{name}.csv"))
    |> send_chunked(200)
    |> write.(&send_part/2)
  end

  # When the browser gives up, the rest goes nowhere
  defp send_part(part, conn) do
    case chunk(conn, part) do
      {:ok, conn} -> conn
      {:error, _closed} -> conn
    end
  end
end
