defmodule BlackboexWeb.Plugs.EmbedSites do
  @moduledoc """
  Says to the browser which sites can show a form or a chat inside them: the ones that its page has,
  and this one. Goes after `put_secure_browser_headers`.
  """

  @behaviour Plug

  import Plug.Conn

  alias Blackboex.Interfaces

  @header "content-security-policy"
  @only_here "frame-ancestors 'self'"

  @impl true
  @spec init(keyword()) :: keyword()
  def init(opts), do: opts

  @impl true
  @spec call(Plug.Conn.t(), keyword()) :: Plug.Conn.t()
  def call(%{params: %{"token" => token}} = conn, _opts) do
    allowed = Enum.join([@only_here | sites(Interfaces.get_by_token(token))], " ")
    update_resp_header(conn, @header, allowed, &String.replace(&1, @only_here, allowed))
  end

  defp sites(%{access: "public", sites: sites}), do: sites
  defp sites(_missing_or_private), do: []
end
