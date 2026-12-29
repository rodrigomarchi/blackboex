defmodule BlackboexWeb.ContentSecurityPolicyTest do
  use BlackboexWeb.ConnCase, async: true

  alias BlackboexWeb.Plugs.ScriptNonce

  test "pages run scripts only from our own files", %{conn: conn} do
    [policy] = conn |> get(~p"/users/log-in") |> get_resp_header("content-security-policy")

    assert policy =~ "script-src 'self';"
    assert policy =~ "object-src 'none'"
  end

  test "ScriptNonce allows the inline scripts that carry the nonce", %{conn: conn} do
    conn =
      conn
      |> put_resp_header("content-security-policy", "default-src 'self'; script-src 'self'; x")
      |> ScriptNonce.call([])

    assert get_resp_header(conn, "content-security-policy") == [
             "default-src 'self'; script-src 'self' 'nonce-#{conn.assigns.script_csp_nonce}'; x"
           ]
  end
end
