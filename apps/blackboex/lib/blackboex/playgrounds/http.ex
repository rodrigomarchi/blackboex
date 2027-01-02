defmodule Blackboex.Playgrounds.Http do
  @moduledoc """
  Safe HTTP client for playground sandbox execution.

  Provides a controlled surface for making HTTP requests from playground code.
  It refuses private addresses (`Blackboex.Network`), and limits the calls of each execution, their
  time and the size of the answer.

  ## Usage in playground code

      alias Blackboex.Playgrounds.Http

      {:ok, resp} = Http.get("https://jsonplaceholder.typicode.com/users/1")
      IO.puts(resp.body)

      {:ok, resp} = Http.post("https://httpbin.org/post", Jason.encode!(%{key: "value"}),
        [{"content-type", "application/json"}])
  """

  alias Blackboex.Network

  @max_calls_per_execution 5
  # A flow with AI takes some seconds. The run itself stops after 15
  @request_timeout 12_000
  @max_body_size 65_536

  @type response :: %{status: integer(), headers: map(), body: String.t()}

  @spec get(String.t(), [{String.t(), String.t()}]) ::
          {:ok, response()} | {:error, String.t()}
  def get(url, headers \\ []) do
    request(:get, url, nil, headers)
  end

  @spec post(String.t(), String.t() | nil, [{String.t(), String.t()}]) ::
          {:ok, response()} | {:error, String.t()}
  def post(url, body \\ nil, headers \\ []) do
    request(:post, url, body, headers)
  end

  @spec put(String.t(), String.t() | nil, [{String.t(), String.t()}]) ::
          {:ok, response()} | {:error, String.t()}
  def put(url, body \\ nil, headers \\ []) do
    request(:put, url, body, headers)
  end

  @spec patch(String.t(), String.t() | nil, [{String.t(), String.t()}]) ::
          {:ok, response()} | {:error, String.t()}
  def patch(url, body \\ nil, headers \\ []) do
    request(:patch, url, body, headers)
  end

  @spec delete(String.t(), [{String.t(), String.t()}]) ::
          {:ok, response()} | {:error, String.t()}
  def delete(url, headers \\ []) do
    request(:delete, url, nil, headers)
  end

  defp request(method, url, body, headers) do
    with :ok <- check_call_count(),
         :ok <- Network.check(url) do
      increment_call_count()
      do_request(method, url, body, headers)
    end
  end

  defp do_request(method, url, body, headers) do
    req_opts =
      [
        method: method,
        url: url,
        headers: headers,
        receive_timeout: @request_timeout,
        connect_options: [timeout: @request_timeout],
        redirect: false,
        retry: false,
        cache: false,
        decode_body: false
      ]
      |> maybe_add_body(body)

    case Req.request(req_opts) do
      {:ok, %Req.Response{status: status, headers: resp_headers, body: resp_body}} ->
        truncated_body = truncate_body(resp_body)
        headers_map = headers_to_map(resp_headers)
        {:ok, %{status: status, headers: headers_map, body: truncated_body}}

      {:error, %Req.TransportError{reason: :timeout}} ->
        {:error, "no answer in #{Blackboex.Duration.words(@request_timeout)}"}

      {:error, %Req.TransportError{reason: reason}} ->
        {:error, "connection error: #{inspect(reason)}"}

      {:error, reason} ->
        {:error, "request failed: #{inspect(reason)}"}
    end
  rescue
    e -> {:error, "request failed: #{Exception.message(e)}"}
  end

  defp maybe_add_body(opts, nil), do: opts
  defp maybe_add_body(opts, body), do: Keyword.put(opts, :body, body)

  defp truncate_body(body) when is_binary(body) do
    if byte_size(body) > @max_body_size do
      binary_part(body, 0, @max_body_size)
    else
      body
    end
  end

  defp truncate_body(body), do: inspect(body)

  defp headers_to_map(headers) do
    Map.new(headers, fn {k, v} ->
      value = if is_list(v), do: Enum.join(v, ", "), else: v
      {k, value}
    end)
  end

  # ── Call count tracking (process dictionary) ─────────────────

  @call_count_key :playground_http_call_count

  defp check_call_count do
    count = Process.get(@call_count_key, 0)

    if count >= @max_calls_per_execution do
      {:error, "HTTP call limit exceeded: max #{@max_calls_per_execution} calls per execution"}
    else
      :ok
    end
  end

  defp increment_call_count do
    count = Process.get(@call_count_key, 0)
    Process.put(@call_count_key, count + 1)
  end

  @doc "The address of this instance, which the playgrounds and the flows can always call."
  @spec base_url() :: String.t()
  def base_url do
    :blackboex
    |> Application.get_env(__MODULE__, [])
    |> Keyword.get(:base_url, "http://localhost:4010")
  end
end
