defmodule Blackboex.FlowHttpStub do
  @moduledoc """
  Answers the requests of the HTTP nodes of flows (`config/test.exs`).

  A test chooses the answer with `Req.Test.stub(Blackboex.FlowHttpStub, fn conn -> ... end)`.
  Without it, the hosts that the templates use answer 200 with what they received.
  """

  @behaviour Plug

  @template_hosts ["httpbin.org", "jsonplaceholder.typicode.com"]

  @impl true
  def init(options), do: options

  @impl true
  def call(conn, _options) do
    if stubbed?(), do: Req.Test.call(conn, __MODULE__), else: echo(conn)
  end

  defp stubbed? do
    is_function(Req.Test.__fetch_plug__(__MODULE__))
  rescue
    RuntimeError -> false
  end

  defp echo(%{host: host}) when host not in @template_hosts,
    do: raise("a flow test tried to reach #{host}")

  defp echo(conn) do
    {:ok, body, conn} = Plug.Conn.read_body(conn)

    Req.Test.json(conn, %{
      "args" => URI.decode_query(conn.query_string),
      "data" => body,
      "headers" => Map.new(conn.req_headers),
      "origin" => "test",
      "json" => decode(body),
      "url" => Plug.Conn.request_url(conn)
    })
  end

  defp decode(body) do
    case Jason.decode(body) do
      {:ok, decoded} -> decoded
      {:error, _reason} -> nil
    end
  end
end
