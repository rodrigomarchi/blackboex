defmodule Blackboex.NetworkGuard do
  @moduledoc """
  Keeps the tests out of the network: `config/test.exs` makes it the default adapter of Req.

  A request to this computer goes through. Any other one raises, so a test that forgets its
  mock fails here and never reaches a real service.
  """

  @local ["localhost", "127.0.0.1", "::1"]

  @doc "Runs a request to this computer and refuses the others."
  @spec run(Req.Request.t()) :: {Req.Request.t(), Req.Response.t() | Exception.t()}
  def run(%Req.Request{url: %URI{host: host}} = request) when host in @local,
    do: Req.Finch.run(request)

  def run(%Req.Request{url: url}), do: raise("a test tried to reach #{url.host}")
end
