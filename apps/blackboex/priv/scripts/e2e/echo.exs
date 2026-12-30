defmodule E2E.Echo do
  @moduledoc """
  Answers the HTTP steps as the public services of the templates do: a list of posts, or what the
  step sent. Many requests must never go to a server of someone else.
  """

  @behaviour Plug

  @impl true
  def init(options), do: options

  @impl true
  def call(%{method: "GET", request_path: "/posts"} = conn, _options) do
    limit = conn.query_string |> URI.decode_query() |> Map.get("_limit", "100")
    Req.Test.json(conn, Enum.map(1..String.to_integer(limit), &post/1))
  end

  def call(%{method: "GET", request_path: "/posts/" <> id} = conn, _options),
    do: Req.Test.json(conn, post(String.to_integer(id)))

  def call(conn, _options) do
    {:ok, body, conn} = Plug.Conn.read_body(conn)

    json =
      case Jason.decode(body) do
        {:ok, decoded} -> decoded
        {:error, _reason} -> nil
      end

    answer = %{
      "id" => 101,
      "method" => conn.method,
      "args" => URI.decode_query(conn.query_string),
      "data" => body,
      "json" => json,
      "url" => Plug.Conn.request_url(conn)
    }

    if conn.request_path == "/posts",
      do: conn |> Plug.Conn.put_status(201) |> Req.Test.json(answer),
      else: Req.Test.json(conn, answer)
  end

  defp post(id), do: %{"id" => id, "userId" => 1, "title" => "Post #{id}", "body" => "Text"}
end
