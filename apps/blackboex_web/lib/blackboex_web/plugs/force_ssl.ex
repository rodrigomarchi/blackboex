defmodule BlackboexWeb.Plugs.ForceSSL do
  @moduledoc """
  Redirects HTTP to HTTPS, and sends HSTS, when the public URL (`APP_URL`) is https.

  Blackboex does not terminate TLS: an https `APP_URL` means a reverse proxy does, so
  `x-forwarded-proto` is trusted in that case only. With an http `APP_URL` this plug
  does nothing, so an instance on localhost or a private network needs no certificate.
  """

  @behaviour Plug

  @impl true
  @spec init(keyword()) :: map()
  def init(opts) do
    %{
      https?: Keyword.get(opts, :https?),
      ssl: Plug.SSL.init(rewrite_on: [:x_forwarded_proto], exclude: ["localhost", "127.0.0.1"])
    }
  end

  @impl true
  @spec call(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def call(conn, %{https?: https?, ssl: ssl}) do
    if https? || (is_nil(https?) && public_url_https?()), do: Plug.SSL.call(conn, ssl), else: conn
  end

  defp public_url_https?, do: BlackboexWeb.Endpoint.config(:url)[:scheme] == "https"
end
