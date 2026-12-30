defmodule BlackboexWeb.ClientIpTest do
  use ExUnit.Case, async: true

  alias BlackboexWeb.ClientIp

  @proxy {172, 18, 0, 1}

  defp find(peer, forwarded, behind_proxy? \\ true),
    do: ClientIp.find(peer, [{"x-forwarded-for", forwarded}], behind_proxy?)

  test "a proxy says who is behind it" do
    assert find(@proxy, "203.0.113.7") == {203, 0, 113, 7}
    assert find({127, 0, 0, 1}, "2001:db8::1") == {0x2001, 0xDB8, 0, 0, 0, 0, 0, 1}
    assert find({0, 0, 0, 0, 0, 0xFFFF, 0x7F00, 1}, "203.0.113.7") == {203, 0, 113, 7}
  end

  # The proxy adds the real one at the end, after what the person wrote
  test "nobody chooses their own address" do
    assert find(@proxy, "1.1.1.1, 203.0.113.7") == {203, 0, 113, 7}
    assert find(@proxy, "1.1.1.1, 203.0.113.7, 10.0.0.2") == {203, 0, 113, 7}
    assert find({198, 51, 100, 4}, "203.0.113.7") == {198, 51, 100, 4}
    assert find(@proxy, "203.0.113.7", false) == @proxy
  end

  test "without a good address, it is the proxy" do
    assert find(@proxy, "unknown, 10.0.0.2") == @proxy
    assert ClientIp.find(@proxy, [], true) == @proxy
  end

  test "a LiveView has the address while it mounts" do
    info = %{peer_data: %{address: {203, 0, 113, 7}}, x_headers: []}
    assert ClientIp.of_socket(%{private: %{connect_info: info}}) == "203.0.113.7"
    assert ClientIp.of_socket(%Phoenix.LiveView.Socket{}) == nil
  end
end
