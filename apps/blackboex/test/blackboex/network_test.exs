defmodule Blackboex.NetworkTest do
  # It changes the settings of the application
  use ExUnit.Case, async: false

  alias Blackboex.Network
  alias Blackboex.Playgrounds.Http

  @moduletag :unit

  setup do
    before = Application.get_env(:blackboex, :private_hosts, [])
    on_exit(fn -> Application.put_env(:blackboex, :private_hosts, before) end)
  end

  test "a public address is fine" do
    for url <- ["https://example.com/a", "http://8.8.8.8", "http://[2606:4700::1111]/"] do
      assert Network.check(url) == :ok
    end
  end

  test "an address of the private network is refused, in any way to write it" do
    for host <- ~w(10.0.0.1 172.16.0.1 172.31.9.9 192.168.1.1 169.254.169.254 127.0.0.1 0.0.0.0
                   100.64.0.1 2130706433 0x7f.1 [::1] [::] [fd00::1] [fe80::1]
                   [::ffff:127.0.0.1] [64:ff9b::10.0.0.1] db.internal localhost LOCALHOST) do
      assert {:error, message} = Network.check("http://#{host}:5432/")
      assert message =~ "private network of the server", host
    end
  end

  test "only http, and with a host" do
    assert {:error, "the address must start with" <> _} = Network.check("ftp://example.com")
    assert {:error, "the address must start with" <> _} = Network.check("example.com/a")
    assert {:error, "the address has no host"} = Network.check("http:///a")
  end

  test "this instance can call itself, and no other port of the same computer" do
    own = Http.base_url()
    assert Network.check(own <> "/webhooks/x") == :ok
    assert {:error, _message} = Network.check("http://localhost:5432")
  end

  test "who takes care of the server allows hosts" do
    Application.put_env(:blackboex, :private_hosts, ["erp.internal", "192.168.1.20:8080"])

    assert Network.check("http://erp.internal:9000/a") == :ok
    assert Network.check("http://192.168.1.20:8080/a") == :ok
    assert {:error, _message} = Network.check("http://192.168.1.20/a")
    assert {:error, _message} = Network.check("http://other.internal/a")
  end

  test "a redirect to the private network is refused too" do
    plug = fn conn ->
      conn
      |> Plug.Conn.put_resp_header("location", "http://169.254.169.254/latest/meta-data")
      |> Plug.Conn.send_resp(302, "")
    end

    assert {:error, %Network.Refused{message: "169.254.169.254 is in" <> _}} =
             [url: "https://example.com", plug: plug, retry: false]
             |> Req.new()
             |> Network.guard()
             |> Req.request()
  end
end
