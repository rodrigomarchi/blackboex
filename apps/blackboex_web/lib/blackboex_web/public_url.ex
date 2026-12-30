defmodule BlackboexWeb.PublicURL do
  @moduledoc "Questions about the public address of this instance (`APP_URL`)."

  @doc """
  True when the public URL is http. `force_ssl` in `config/prod.exs` then leaves the request
  alone, so an instance on localhost or a private network needs no certificate.
  """
  @spec http?() :: boolean()
  def http?, do: scheme(BlackboexWeb.Endpoint) != "https"

  @spec http?(Plug.Conn.t()) :: boolean()
  def http?(%Plug.Conn{private: %{phoenix_endpoint: endpoint}}), do: scheme(endpoint) != "https"
  def http?(%Plug.Conn{}), do: http?()

  defp scheme(endpoint), do: endpoint.config(:url)[:scheme]
end
