defmodule Blackboex.CodeGen.BufferedConnAdapter do
  @moduledoc """
  In-memory `Plug.Conn.Adapter` used while user code runs in the sandbox.

  HTTP servers accept a response only from the process that owns the request, and
  user code runs in another process. With this adapter the user module "sends" to
  memory, and `Blackboex.CodeGen.Sandbox` sends the buffered response from the
  owner process.

  The request body is always empty: the endpoint has already parsed it into
  `conn.body_params`. Files, chunks, pushes and upgrades are not supported.
  """

  @behaviour Plug.Conn.Adapter

  alias Plug.Conn.Query

  @secret_headers ~w(authorization cookie x-api-key)

  @doc "Detaches `conn` from the HTTP server, so that any process can respond to it."
  @spec wrap(Plug.Conn.t()) :: Plug.Conn.t()
  def wrap(%Plug.Conn{} = conn) do
    state = %{
      peer: %{address: conn.remote_ip, port: 0, ssl_cert: nil},
      protocol: Plug.Conn.get_http_protocol(conn)
    }

    # User code must not reach the session of the visitor or the secrets of the instance.
    # `private` also holds `before_send` callbacks, which belong to the real response.
    %{
      conn
      | adapter: {__MODULE__, state},
        owner: nil,
        private: %{},
        secret_key_base: nil,
        cookies: %Plug.Conn.Unfetched{aspect: :cookies},
        req_cookies: %Plug.Conn.Unfetched{aspect: :cookies},
        req_headers: Enum.reject(conn.req_headers, fn {name, _} -> name in @secret_headers end)
    }
  end

  @doc "A request that comes from inside the platform, with no HTTP server."
  @spec request(String.t(), [String.t()], map()) :: Plug.Conn.t()
  def request(method, path_info, params) do
    in_query? = method in ~w(GET DELETE)

    %Plug.Conn{
      adapter:
        {__MODULE__,
         %{peer: %{address: {127, 0, 0, 1}, port: 0, ssl_cert: nil}, protocol: :"HTTP/1.1"}},
      owner: self(),
      method: method,
      host: "localhost",
      remote_ip: {127, 0, 0, 1},
      path_info: path_info,
      request_path: "/" <> Enum.join(path_info, "/"),
      query_string: if(in_query?, do: Query.encode(params), else: ""),
      query_params: if(in_query?, do: params, else: %{}),
      body_params: if(in_query?, do: %{}, else: params),
      params: params,
      req_headers: [{"content-type", "application/json"}]
    }
  end

  @impl true
  def send_resp(state, _status, _headers, body), do: {:ok, IO.iodata_to_binary(body), state}

  @impl true
  def read_req_body(state, _opts), do: {:ok, "", state}

  @impl true
  def get_peer_data(state), do: state.peer

  @impl true
  def get_http_protocol(state), do: state.protocol

  @impl true
  @spec send_file(term(), term(), term(), term(), term(), term()) :: no_return()
  def send_file(_state, _status, _headers, _path, _offset, _length), do: unsupported!("send_file")

  @impl true
  @spec send_chunked(term(), term(), term()) :: no_return()
  def send_chunked(_state, _status, _headers), do: unsupported!("send_chunked")

  @impl true
  def chunk(_state, _body), do: {:error, :not_supported}

  @impl true
  def inform(_state, _status, _headers), do: {:error, :not_supported}

  @impl true
  def upgrade(_state, _protocol, _opts), do: {:error, :not_supported}

  @spec unsupported!(String.t()) :: no_return()
  defp unsupported!(name), do: raise(ArgumentError, "#{name} is not supported in API handlers")
end
