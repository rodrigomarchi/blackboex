defmodule BlackboexWeb.Plugs.ForceSSLTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :unit

  alias BlackboexWeb.Plugs.ForceSSL

  defp request(host, headers \\ []) do
    conn = %{build_conn(:get, "/") | host: host}
    Enum.reduce(headers, conn, fn {name, value}, conn -> put_req_header(conn, name, value) end)
  end

  test "does nothing when the public URL is http" do
    conn = ForceSSL.call(request("192.168.0.10"), ForceSSL.init([]))
    refute conn.halted
  end

  test "redirects to https when the public URL is https" do
    conn = ForceSSL.call(request("blackboex.test"), ForceSSL.init(https?: true))
    assert conn.halted
    assert get_resp_header(conn, "location") == ["https://blackboex.test/"]
  end

  test "accepts requests that the proxy received over https" do
    conn = request("blackboex.test", [{"x-forwarded-proto", "https"}])
    conn = ForceSSL.call(conn, ForceSSL.init(https?: true))
    refute conn.halted
    assert conn.scheme == :https
    assert [_hsts] = get_resp_header(conn, "strict-transport-security")
  end

  test "does not redirect calls from the server to itself" do
    conn = ForceSSL.call(request("localhost"), ForceSSL.init(https?: true))
    refute conn.halted
  end
end
