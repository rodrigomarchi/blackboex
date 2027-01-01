defmodule BlackboexWeb.Plugs.RefuseNull do
  @moduledoc """
  Answers 400 when the address has a null character (`%00`). PostgreSQL does not accept it in
  a text, so every screen and endpoint that looks for something by its address would fail.
  """

  @behaviour Plug

  import Plug.Conn

  @impl true
  def init(options), do: options

  @impl true
  def call(conn, _options) do
    if String.contains?(conn.request_path <> "?" <> conn.query_string, ["%00", <<0>>]),
      do: conn |> send_resp(400, "Bad Request") |> halt(),
      else: conn
  end
end
