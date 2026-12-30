defmodule BlackboexWeb.ClientIp do
  @moduledoc """
  The address of who is on the other side. The limits of calls and the activity use it.

  With HTTPS, a proxy is in front of this server, and every connection comes from it. The proxy
  writes the real address at the end of `x-forwarded-for`. Anybody can write that header too, so it
  only counts when the connection comes from a private network and `APP_URL` is https.
  """
  @behaviour Plug

  alias BlackboexWeb.PublicURL

  @impl Plug
  @spec init(term()) :: term()
  def init(opts), do: opts

  @doc "Puts the address in `conn.remote_ip`."
  @impl Plug
  @spec call(Plug.Conn.t(), term()) :: Plug.Conn.t()
  def call(conn, _opts), do: %{conn | remote_ip: find(conn.remote_ip, conn.req_headers)}

  @doc "The address as a text. Only while a LiveView mounts."
  @spec of_socket(Phoenix.LiveView.Socket.t()) :: String.t() | nil
  def of_socket(%{private: %{connect_info: %Plug.Conn{remote_ip: ip}}}), do: to_text(ip)

  def of_socket(%{private: %{connect_info: %{peer_data: %{address: ip}} = info}}),
    do: ip |> find(info[:x_headers] || []) |> to_text()

  def of_socket(_socket), do: nil

  @spec to_text(:inet.ip_address()) :: String.t()
  def to_text(ip), do: ip |> :inet.ntoa() |> to_string()

  @doc false
  @spec find(:inet.ip_address(), [{String.t(), String.t()}], boolean()) :: :inet.ip_address()
  def find(peer, headers, behind_proxy? \\ not PublicURL.http?()) do
    if behind_proxy? and private?(peer), do: forwarded(headers) || peer, else: peer
  end

  # Each proxy adds the address that it sees at the end, so the last public one is the real one
  defp forwarded(headers) do
    addresses =
      for {"x-forwarded-for", value} <- headers,
          text <- String.split(value, ","),
          {:ok, ip} <- [text |> String.trim() |> String.to_charlist() |> :inet.parse_address()],
          do: ip

    addresses |> Enum.reverse() |> Enum.find(&(not private?(&1)))
  end

  defp private?({127, _, _, _}), do: true
  defp private?({10, _, _, _}), do: true
  defp private?({172, second, _, _}) when second in 16..31, do: true
  defp private?({192, 168, _, _}), do: true
  defp private?({0, 0, 0, 0, 0, 0, 0, 1}), do: true
  defp private?({first, _, _, _, _, _, _, _}) when first in 0xFC00..0xFDFF, do: true

  # An IPv4 address inside an IPv6 one
  defp private?({0, 0, 0, 0, 0, 0xFFFF, high, low}),
    do: private?({div(high, 256), rem(high, 256), div(low, 256), rem(low, 256)})

  defp private?(_public), do: false
end
