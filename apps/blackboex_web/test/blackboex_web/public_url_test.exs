defmodule BlackboexWeb.PublicURLTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :unit

  defmodule HttpsEndpoint do
    @spec config(:url) :: keyword()
    def config(:url), do: [scheme: "https", host: "blackboex.test"]
  end

  # The real production options: only the prod build compiles them into the endpoint
  defp force_ssl(conn) do
    options =
      "../../../../config/prod.exs"
      |> Path.expand(__DIR__)
      |> Config.Reader.read!(env: :prod)
      |> get_in([:blackboex_web, BlackboexWeb.Endpoint, :force_ssl])

    Plug.SSL.call(conn, Plug.SSL.init(options))
  end

  defp request(host, path \\ "/"), do: %{build_conn(:get, path) | host: host}
  defp public_https(conn), do: put_private(conn, :phoenix_endpoint, HttpsEndpoint)

  test "does nothing when the public URL is http" do
    refute force_ssl(request("192.168.0.10")).halted
  end

  test "redirects to https when the public URL is https" do
    conn = "blackboex.test" |> request() |> public_https() |> force_ssl()
    assert conn.halted
    assert get_resp_header(conn, "location") == ["https://blackboex.test/"]
  end

  test "accepts requests that the proxy received over https" do
    conn =
      "blackboex.test"
      |> request()
      |> public_https()
      |> put_req_header("x-forwarded-proto", "https")
      |> force_ssl()

    refute conn.halted
    assert conn.scheme == :https
    assert [_hsts] = get_resp_header(conn, "strict-transport-security")
  end

  test "does not redirect probes or calls from the server to itself" do
    for conn <- [
          request("localhost"),
          request("10.0.0.5", "/health/ready"),
          request("10.0.0.5", "/metrics")
        ] do
      refute conn |> public_https() |> force_ssl() |> Map.fetch!(:halted)
    end
  end
end
