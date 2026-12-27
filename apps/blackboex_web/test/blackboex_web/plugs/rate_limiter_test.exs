defmodule BlackboexWeb.Plugs.RateLimiterTest do
  use BlackboexWeb.ConnCase, async: false

  @moduletag :unit

  alias BlackboexWeb.Plugs.RateLimiter

  describe "check_rate/2" do
    test "allows requests within IP limit" do
      conn = build_conn(:get, "/api/org/test")
      metadata = %{api_id: Ecto.UUID.generate(), requires_auth: false, visibility: "public"}

      assert {:ok, conn} = RateLimiter.check_rate(conn, metadata)
      assert get_resp_header(conn, "x-ratelimit-limit") == ["100"]

      remaining = get_resp_header(conn, "x-ratelimit-remaining")
      assert length(remaining) == 1
    end

    test "denies requests beyond IP limit" do
      metadata = %{api_id: Ecto.UUID.generate(), requires_auth: false, visibility: "public"}
      ip = {10, 0, 0, unique_integer()}

      # Exhaust the limit
      for _ <- 1..100 do
        conn = %{build_conn(:get, "/api/org/test") | remote_ip: ip}
        assert {:ok, _conn} = RateLimiter.check_rate(conn, metadata)
      end

      # Next request should be denied
      conn = %{build_conn(:get, "/api/org/test") | remote_ip: ip}
      assert {:error, :rate_limited, retry_after} = RateLimiter.check_rate(conn, metadata)
      assert is_integer(retry_after)
      assert retry_after >= 0
    end
  end

  describe "check_key_rate/1" do
    test "denies requests beyond the limit configured on the key" do
      api_key = %{id: Ecto.UUID.generate(), rate_limit: 2}
      conn = :get |> build_conn("/api/org/test") |> Plug.Conn.assign(:api_key, api_key)

      assert {:ok, _conn} = RateLimiter.check_key_rate(conn)
      assert {:ok, _conn} = RateLimiter.check_key_rate(conn)
      assert {:error, :rate_limited, _retry} = RateLimiter.check_key_rate(conn)
    end

    test "allows requests without an API key" do
      assert {:ok, _conn} = RateLimiter.check_key_rate(build_conn(:get, "/api/org/test"))
    end
  end

  describe "check_rate_draft/1" do
    test "allows requests within draft limit (20/min)" do
      ip = {10, 2, 0, unique_integer()}
      conn = %{build_conn(:get, "/api/org/test") | remote_ip: ip}

      assert {:ok, _conn} = RateLimiter.check_rate_draft(conn)
    end

    test "denies requests beyond draft limit (20/min)" do
      ip = {10, 3, 0, unique_integer()}

      for _ <- 1..20 do
        conn = %{build_conn(:get, "/api/org/test") | remote_ip: ip}
        assert {:ok, _conn} = RateLimiter.check_rate_draft(conn)
      end

      conn = %{build_conn(:get, "/api/org/test") | remote_ip: ip}
      assert {:error, :rate_limited, retry_after} = RateLimiter.check_rate_draft(conn)
      assert is_integer(retry_after)
      assert retry_after >= 0
    end

    test "returns retry_after in seconds (not milliseconds)" do
      ip = {10, 4, 0, unique_integer()}

      for _ <- 1..20 do
        conn = %{build_conn(:get, "/api/org/test") | remote_ip: ip}
        RateLimiter.check_rate_draft(conn)
      end

      conn = %{build_conn(:get, "/api/org/test") | remote_ip: ip}
      {:error, :rate_limited, retry_after} = RateLimiter.check_rate_draft(conn)

      # Retry-after should be in seconds (< 120), not milliseconds (60_000+)
      assert retry_after < 120
    end
  end

  defp unique_integer, do: System.unique_integer([:positive]) |> rem(254) |> Kernel.+(1)
end
