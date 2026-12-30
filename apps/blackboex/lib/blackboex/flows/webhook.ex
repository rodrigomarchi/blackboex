defmodule Blackboex.Flows.Webhook do
  @moduledoc """
  Who can start a flow through its address, and what the flow sees of the request.

  Each flow has a secret. The caller sends it (`authorization: Bearer <secret>`), or signs the
  body with it. The header says the format of the signature, so there is nothing to configure.
  """

  alias Blackboex.Flows.Flow

  @type headers :: %{String.t() => String.t()}

  # How old a signed request can be, in seconds
  @tolerance 300

  # They open something, here or in another system, so they are not saved with the execution
  @secret_headers ~w(authorization proxy-authorization cookie x-api-key)

  @spec new_secret() :: String.t()
  def new_secret, do: 32 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false)

  @doc "Whether the request has the secret of the flow, or a signature made with it."
  @spec allowed?(Flow.t(), headers(), binary()) :: boolean()
  def allowed?(%{webhook_secret: secret}, %{"authorization" => "Bearer " <> key}, _body),
    do: same?(key, secret)

  def allowed?(%{webhook_secret: secret}, headers, body), do: signed?(headers, body, secret)

  @doc "What the flow reads in `state[\"request\"]`."
  @spec request(String.t(), headers(), map()) :: map()
  def request(method, headers, query),
    do: %{"method" => method, "headers" => Map.drop(headers, @secret_headers), "query" => query}

  # ── Signatures ───────────────────────────────────────────────

  defp signed?(%{"x-hub-signature-256" => signature}, body, secret),
    do: same?(signature, "sha256=" <> hex(secret, body))

  defp signed?(%{"x-shopify-hmac-sha256" => signature}, body, secret),
    do: same?(signature, base64(secret, body))

  defp signed?(%{"stripe-signature" => signature}, body, secret) do
    parts = for part <- String.split(signature, ","), do: String.split(part, "=", parts: 2)
    time = Enum.find_value(parts, "", &if(match?(["t", _], &1), do: List.last(&1)))
    expected = hex(secret, "#{time}.#{body}")

    recent?(time) and
      Enum.any?(parts, &(match?(["v1", _], &1) and same?(List.last(&1), expected)))
  end

  defp signed?(
         %{"x-slack-signature" => signature, "x-slack-request-timestamp" => time},
         body,
         secret
       ),
       do: recent?(time) and same?(signature, "v0=" <> hex(secret, "v0:#{time}:#{body}"))

  # https://www.standardwebhooks.com
  defp signed?(
         %{"webhook-signature" => signatures, "webhook-id" => id, "webhook-timestamp" => time},
         body,
         secret
       ) do
    expected = "v1," <> base64(standard_secret(secret), "#{id}.#{time}.#{body}")
    recent?(time) and signatures |> String.split(" ") |> Enum.any?(&same?(&1, expected))
  end

  defp signed?(_headers, _body, _secret), do: false

  defp standard_secret("whsec_" <> encoded = secret) do
    case Base.decode64(encoded, padding: false) do
      {:ok, decoded} -> decoded
      :error -> secret
    end
  end

  defp standard_secret(secret), do: secret

  defp recent?(time) do
    case Integer.parse(time) do
      {seconds, ""} -> abs(System.os_time(:second) - seconds) <= @tolerance
      _not_a_time -> false
    end
  end

  defp same?(one, other), do: Plug.Crypto.secure_compare(one, other)
  defp hex(secret, text), do: secret |> mac(text) |> Base.encode16(case: :lower)
  defp base64(secret, text), do: secret |> mac(text) |> Base.encode64()
  defp mac(secret, text), do: :crypto.mac(:hmac, :sha256, secret, text)
end
