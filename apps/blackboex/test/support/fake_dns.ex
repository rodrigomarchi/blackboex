defmodule Blackboex.FakeDns do
  @moduledoc """
  The addresses of names in the tests (`config/test.exs`), which never ask a real server.

  `*.internal` is in a private network, `localhost` is this computer, and any other name is public.
  """

  @doc "The same as `:inet.getaddrs/2`."
  @spec getaddrs(charlist(), :inet | :inet6) ::
          {:ok, [:inet.ip_address()]} | {:error, :nxdomain}
  def getaddrs(_host, :inet6), do: {:error, :nxdomain}

  def getaddrs(host, :inet) do
    host = host |> to_string() |> String.downcase()

    cond do
      host == "localhost" -> {:ok, [{127, 0, 0, 1}]}
      String.ends_with?(host, ".internal") -> {:ok, [{10, 0, 0, 8}]}
      true -> {:ok, [{203, 0, 113, 7}]}
    end
  end
end
