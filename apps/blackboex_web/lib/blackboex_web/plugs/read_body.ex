defmodule BlackboexWeb.Plugs.ReadBody do
  @moduledoc """
  `Plug.Parsers`, but a body that cannot be read gives an answer in JSON to other systems: the
  addresses of flows and APIs. Without this, they receive a page of HTML.
  """

  @behaviour Plug

  import Plug.Conn

  alias Plug.Parsers

  @impl true
  def init(options), do: {Parsers.init(options), Keyword.fetch!(options, :length)}

  @impl true
  def call(%{path_info: [first | _rest]} = conn, {options, length})
      when first in ["webhooks", "api"] do
    Parsers.call(conn, options)
  rescue
    Parsers.RequestTooLargeError ->
      refuse(conn, 413, "the body is too large: #{div(length, 1_000_000)} MB at most")

    _error in [Parsers.ParseError, Parsers.BadEncodingError, Plug.Conn.InvalidQueryError] ->
      refuse(conn, 400, "the body is not valid: it is not what its content-type says")
  end

  def call(conn, {options, _length}), do: Parsers.call(conn, options)

  defp refuse(conn, status, problem) do
    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, Jason.encode!(%{error: problem}))
    |> halt()
  end
end
