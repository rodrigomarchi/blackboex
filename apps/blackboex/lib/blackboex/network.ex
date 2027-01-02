defmodule Blackboex.Network do
  @moduledoc """
  Where the code of people can call: the HTTP steps of flows and the playgrounds.

  Who writes a flow is not always who takes care of the server. So an address of the private network,
  such as the database, another container or the metadata of the cloud, is refused. There are two
  exceptions: this same instance, and the hosts in the setting `PRIVATE_HOSTS`.

  `guard/1` checks each request, and so each redirect too.
  """

  defmodule Refused do
    @moduledoc "The address is in the private network of the server."
    defexception [:message]
  end

  alias Blackboex.Playgrounds.Http

  # An address of IPv6 that carries one of IPv4 is checked as the one that it carries
  @private [
    {{0, 0, 0, 0}, 8},
    {{10, 0, 0, 0}, 8},
    {{100, 64, 0, 0}, 10},
    {{127, 0, 0, 0}, 8},
    {{169, 254, 0, 0}, 16},
    {{172, 16, 0, 0}, 12},
    {{192, 168, 0, 0}, 16},
    {{224, 0, 0, 0}, 3},
    {{0, 0, 0, 0, 0, 0, 0, 0}, 127},
    {{0xFC00, 0, 0, 0, 0, 0, 0, 0}, 7},
    {{0xFE80, 0, 0, 0, 0, 0, 0, 0}, 10},
    {{0xFF00, 0, 0, 0, 0, 0, 0, 0}, 8}
  ]

  @doc "Makes the request stop with `Refused` when it, or a redirect, goes to a private address."
  @spec guard(Req.Request.t()) :: Req.Request.t()
  def guard(request) do
    Req.Request.prepend_request_steps(request,
      private_network: fn request ->
        case check(request.url) do
          :ok -> request
          {:error, message} -> Req.Request.halt(request, %Refused{message: message})
        end
      end
    )
  end

  @doc "If the code of people can call this address. The error is a sentence for who wrote it."
  @spec check(String.t() | URI.t()) :: :ok | {:error, String.t()}
  def check(url) do
    uri = URI.parse(url)

    cond do
      uri.scheme not in ["http", "https"] ->
        {:error, "the address must start with http:// or https://"}

      uri.host in [nil, ""] ->
        {:error, "the address has no host"}

      allowed?(uri) or not Enum.any?(addresses(uri.host), &private?/1) ->
        :ok

      true ->
        {:error,
         "#{uri.host} is in the private network of the server. " <>
           "Who takes care of the server can allow it in PRIVATE_HOSTS"}
    end
  end

  # The port counts for this instance: the same computer can have a database
  defp allowed?(uri) do
    Enum.any?(own_addresses(), &(same_host?(&1, uri) and &1.port == uri.port)) or
      Enum.any?(private_hosts(), fn allowed ->
        allowed = URI.parse("//" <> allowed)
        same_host?(allowed, uri) and allowed.port in [nil, uri.port]
      end)
  end

  defp same_host?(%{host: one}, %{host: other}) when is_binary(one) and is_binary(other),
    do: String.downcase(one) == String.downcase(other)

  defp same_host?(_one, _other), do: false

  defp own_addresses do
    [
      Http.base_url(),
      Application.get_env(:blackboex, :public_url)
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.map(&URI.parse/1)
  end

  defp private_hosts, do: Application.get_env(:blackboex, :private_hosts, [])

  # A name that does not exist has no address, and the request says so
  defp addresses(host) do
    host = String.to_charlist(host)

    case :inet.parse_address(host) do
      {:ok, address} -> [address]
      {:error, _reason} -> Enum.flat_map([:inet, :inet6], &resolve(host, &1))
    end
  end

  defp resolve(host, family) do
    resolver = Application.get_env(:blackboex, :dns_resolver, :inet)

    case resolver.getaddrs(host, family) do
      {:ok, addresses} -> addresses
      {:error, _reason} -> []
    end
  end

  # The ways to write an address of IPv4 in IPv6: mapped, and through NAT64
  defp private?({0, 0, 0, 0, 0, 0xFFFF, high, low}), do: private?(ipv4(high, low))
  defp private?({0x64, 0xFF9B, 0, 0, 0, 0, high, low}), do: private?(ipv4(high, low))

  defp private?(address) do
    Enum.any?(@private, fn {network, size} ->
      tuple_size(network) == tuple_size(address) and
        prefix(network, size) == prefix(address, size)
    end)
  end

  defp ipv4(high, low) do
    <<a, b, c, d>> = <<high::16, low::16>>
    {a, b, c, d}
  end

  defp prefix(address, size) do
    bits = if tuple_size(address) == 4, do: 8, else: 16
    all = for part <- Tuple.to_list(address), into: <<>>, do: <<part::size(bits)>>
    <<prefix::bitstring-size(^size), _rest::bitstring>> = all
    prefix
  end
end
