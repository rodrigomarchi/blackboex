defmodule BlackboexWeb.Plugs.ScriptNonce do
  @moduledoc """
  Lets the inline scripts of a page run when they carry the nonce of the response, in
  `@script_csp_nonce`. Used by the development tools, which are not our own pages.
  """

  @behaviour Plug

  import Plug.Conn

  @header "content-security-policy"

  @impl true
  @spec init(keyword()) :: keyword()
  def init(opts), do: opts

  @impl true
  @spec call(Plug.Conn.t(), keyword()) :: Plug.Conn.t()
  def call(conn, _opts) do
    nonce = 16 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false)
    allowed = "script-src 'self' 'nonce-#{nonce}'"

    conn
    |> assign(:script_csp_nonce, nonce)
    |> update_resp_header(@header, allowed, &String.replace(&1, "script-src 'self'", allowed))
  end
end
