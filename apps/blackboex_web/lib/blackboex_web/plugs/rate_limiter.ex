defmodule BlackboexWeb.Plugs.RateLimiter do
  @moduledoc """
  Rate limiting for published API requests.

  Applies 3 layers of rate limiting:
  1. Per IP: 100 req/min (`check_rate/2`, before authentication)
  2. Per API (global): 1000 req/min (`check_rate/2`, before authentication)
  3. Per API key: 60 req/min, configurable per key (`check_key_rate/1`, after
     authentication, because it needs the key in `conn.assigns.api_key`)

  Called inline from DynamicApiRouter, not as a Plug.
  """

  alias Blackboex.Telemetry.Events
  alias BlackboexWeb.ClientIp
  alias BlackboexWeb.RateLimiterBackend

  import Plug.Conn

  @ip_limit 100
  @ip_scale :timer.minutes(1)
  @default_key_limit 60
  @key_scale :timer.minutes(1)
  @api_global_limit 1000
  @api_scale :timer.minutes(1)
  @flow_limit 300
  @flow_scale :timer.minutes(1)
  @draft_ip_limit 20
  @password_limit 20
  @password_scale :timer.minutes(15)
  @draft_ip_scale :timer.minutes(1)

  @spec check_rate(Plug.Conn.t(), map()) ::
          {:ok, Plug.Conn.t()} | {:error, :rate_limited, non_neg_integer()}
  def check_rate(conn, metadata) do
    with {:ok, conn} <- check_ip_limit(conn) do
      check_api_global_limit(conn, metadata)
    end
  end

  @doc "Lighter rate limit for draft/compiled (non-published) APIs: IP-only at #{@draft_ip_limit} req/min."
  @spec check_rate_draft(Plug.Conn.t()) ::
          {:ok, Plug.Conn.t()} | {:error, :rate_limited, non_neg_integer()}
  def check_rate_draft(conn) do
    ip = ClientIp.to_text(conn.remote_ip)

    case RateLimiterBackend.hit(
           "draft_ip:#{ip}",
           @draft_ip_scale,
           @draft_ip_limit
         ) do
      {:allow, _count} ->
        {:ok, conn}

      {:deny, retry_after_ms} ->
        ip = ClientIp.to_text(conn.remote_ip)
        Events.emit_rate_limit_rejected(%{type: :draft, key: ip})
        {:error, :rate_limited, div(retry_after_ms, 1000)}
    end
  end

  @doc "Whether the address can try another password. Only the wrong ones count, `wrong_password/1`."
  @spec check_passwords(Plug.Conn.t()) :: :ok | {:error, :rate_limited}
  def check_passwords(conn) do
    wrong = RateLimiterBackend.get(password_key(conn), @password_scale)
    if wrong < @password_limit, do: :ok, else: {:error, :rate_limited}
  end

  @spec wrong_password(Plug.Conn.t()) :: :ok
  def wrong_password(conn) do
    RateLimiterBackend.inc(password_key(conn), @password_scale)
    :ok
  end

  defp password_key(conn), do: "password:#{ClientIp.to_text(conn.remote_ip)}"

  defp check_ip_limit(conn) do
    ip = ClientIp.to_text(conn.remote_ip)

    case RateLimiterBackend.hit("ip:#{ip}", @ip_scale, @ip_limit) do
      {:allow, count} ->
        conn =
          conn
          |> put_resp_header("x-ratelimit-limit", to_string(@ip_limit))
          |> put_resp_header("x-ratelimit-remaining", to_string(max(@ip_limit - count, 0)))

        {:ok, conn}

      {:deny, retry_after_ms} ->
        Events.emit_rate_limit_rejected(%{type: :ip, key: ip})
        {:error, :rate_limited, div(retry_after_ms, 1000)}
    end
  end

  @doc "Per-key limit. Must run after authentication; requests without a key pass through."
  @spec check_key_rate(Plug.Conn.t()) ::
          {:ok, Plug.Conn.t()} | {:error, :rate_limited, non_neg_integer()}
  def check_key_rate(conn) do
    case conn.assigns[:api_key] do
      nil ->
        {:ok, conn}

      api_key ->
        limit = api_key.rate_limit || @default_key_limit

        case RateLimiterBackend.hit("key:#{api_key.id}", @key_scale, limit) do
          {:allow, _count} ->
            {:ok, conn}

          {:deny, retry_after_ms} ->
            Events.emit_rate_limit_rejected(%{type: :api_key, key: api_key.id})
            {:error, :rate_limited, div(retry_after_ms, 1000)}
        end
    end
  end

  @doc "Limit of a flow, #{@flow_limit} a minute. Count only the calls that have its secret."
  @spec check_flow_rate(Ecto.UUID.t()) :: :ok | {:error, :rate_limited, pos_integer()}
  def check_flow_rate(flow_id) do
    case RateLimiterBackend.hit("flow:#{flow_id}", @flow_scale, @flow_limit) do
      {:allow, _count} ->
        :ok

      {:deny, retry_after_ms} ->
        Events.emit_rate_limit_rejected(%{type: :flow, key: flow_id})
        {:error, :rate_limited, max(div(retry_after_ms, 1000), 1)}
    end
  end

  defp check_api_global_limit(conn, metadata) do
    api_id = metadata.api_id

    case RateLimiterBackend.hit("api:#{api_id}", @api_scale, @api_global_limit) do
      {:allow, _count} ->
        {:ok, conn}

      {:deny, retry_after_ms} ->
        Events.emit_rate_limit_rejected(%{type: :global, key: api_id})
        {:error, :rate_limited, div(retry_after_ms, 1000)}
    end
  end
end
