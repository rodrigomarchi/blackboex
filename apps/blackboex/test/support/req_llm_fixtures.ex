defmodule Blackboex.ReqLLMFixtures do
  @moduledoc """
  Replays recorded answers of real LLM providers, so tests need no key and no network.

  The recordings come from the test suite of ReqLLM and keep its format and paths:
  `req_llm_fixtures/<provider>/<model>/<scenario>.json.gz`. See the README there.

  ReqLLM replays them inside its own test modules. Here a local HTTP server sends the same
  bytes, so the whole path of Blackboex runs: options, request, HTTP, streaming and usage.
  """

  @root Path.expand("req_llm_fixtures", __DIR__)

  # ReqLLM 1.33 raises on these: OpenRouter sent a number in "logprobs", not a map
  @undecodable [
    "openrouter/qwen_qwen3_next_80b_a3b_thinking/multi_tool",
    "openrouter/qwen_qwen3_next_80b_a3b_thinking/object_basic",
    "openrouter/qwen_qwen3_next_80b_a3b_thinking/reasoning_streaming",
    "openrouter/qwen_qwen3_next_80b_a3b_thinking/tool_round_trip_1"
  ]

  # The provider answered without the thing that the scenario asks for
  @without_answer [
    # an error inside the stream: the model filled the tool with wrong types
    "groq/meta_llama_llama_4_scout_17b_16e_instruct/object_streaming",
    # Chat Completions, but ReqLLM calls the model through Responses today
    "azure/gpt_4o/logprobs_non_streaming",
    # the error is the subject of the test
    "amazon_bedrock/amazon_nova_lite_v1_0/converse_stream_validation_exception",
    # an empty message, without tokens
    "openrouter/minimax_minimax_m1/object_basic",
    "openrouter/minimax_minimax_m1/object_streaming",
    "openrouter/minimax_minimax_m2_free/object_basic",
    "openrouter/minimax_minimax_m2_free/object_streaming",
    "openrouter/qwen_qwen3_coder/object_streaming",
    # the tool call is inside the text
    "azure/mai_ds_r1/multi_tool",
    "openrouter/mistralai_mistral_small_3_2_24b_instruct/multi_tool",
    # a body of zero bytes
    "xai/grok_4_fast/reasoning_streaming"
  ]

  @type recording :: %{
          provider: String.t(),
          model: String.t(),
          scenario: String.t(),
          url: URI.t(),
          status: pos_integer(),
          content_type: String.t(),
          chunks: [binary()],
          answered?: boolean()
        }

  @doc "Lists the providers that have recordings."
  @spec providers() :: [String.t()]
  def providers,
    do:
      [@root, "*", "*"]
      |> dirs()
      |> Enum.map(&(&1 |> Path.dirname() |> Path.basename()))
      |> Enum.uniq()

  @doc "Lists the folders of the recorded models of a provider."
  @spec models(String.t()) :: [String.t()]
  def models(provider), do: [@root, provider, "*"] |> dirs() |> Enum.map(&Path.basename/1)

  defp dirs(parts), do: parts |> Path.join() |> Path.wildcard() |> Enum.filter(&File.dir?/1)

  @doc "Reads a recording. Returns `nil` when the model has none for the scenario."
  @spec recording(String.t(), String.t(), String.t()) :: recording() | nil
  def recording(provider, model, scenario) do
    name = Path.join([provider, model, scenario])

    with false <- name in @undecodable,
         {:ok, zipped} <- File.read(Path.join(@root, name <> ".json.gz")) do
      zipped
      |> :zlib.gunzip()
      |> Jason.decode!()
      |> build(provider, model, scenario)
      |> Map.put(:answered?, name not in @without_answer)
    else
      _ -> nil
    end
  end

  @doc """
  Returns the recording, or a similar one when it no longer fits the request.

  ReqLLM calls some models today through another API than when they were recorded: GPT-4.1
  in Azure, for example, changed from Chat Completions to Responses.
  """
  @spec matching(recording(), String.t()) :: recording()
  def matching(recording, path) do
    wanted = protocol(path)

    if protocol(recording.url.path) == wanted do
      recording
    else
      [recording.provider | providers()]
      |> Stream.flat_map(fn provider -> Stream.map(models(provider), &{provider, &1}) end)
      |> Stream.map(fn {provider, model} -> recording(provider, model, recording.scenario) end)
      |> Enum.find(recording, &(&1 && &1.status == 200 && protocol(&1.url.path) == wanted))
    end
  end

  @doc """
  Starts a server that answers every request with a recording.

  `pick` receives the path of the request. Each request also goes to the caller as
  `{:llm_request, %{url: url, headers: headers, body: body}}`. Returns the options that
  send the calls of ReqLLM to the server, instead of to the provider. Streaming takes no
  option for that: `config/test.exs` sets `Blackboex.ReqLLMFixtures.Redirect`.
  """
  @spec replay((String.t() -> recording())) :: keyword()
  def replay(pick) do
    test = self()

    server =
      ExUnit.Callbacks.start_supervised!(
        {Bandit,
         plug: {__MODULE__.Server, {test, pick}}, port: 0, ip: :loopback, startup_log: false},
        id: make_ref()
      )

    {:ok, {_address, port}} = ThousandIsland.listener_info(server)
    Process.put(__MODULE__, port)

    [req_http_options: [adapter: __MODULE__.Buffered], max_retries: 0]
  end

  @doc "Port of the replay server that this process, or one that started it, is using."
  @spec port() :: :inet.port_number() | nil
  def port do
    related = Process.get(:"$callers", []) ++ Process.get(:"$ancestors", [])

    Enum.find_value([self() | Enum.filter(related, &is_pid/1)], fn pid ->
      with {:dictionary, dictionary} <- Process.info(pid, :dictionary),
           {__MODULE__, port} <- List.keyfind(dictionary, __MODULE__, 0),
           do: port
    end)
  end

  @doc "Name of the wire protocol that a request path belongs to."
  @spec protocol(String.t()) :: String.t()
  def protocol(path) do
    action = path |> String.split(["/", ":"]) |> List.last()

    case action do
      "streamGenerateContent" -> "generateContent"
      "streamRawPredict" -> "rawPredict"
      "converse-stream" -> "converse"
      other -> other
    end
  end

  defp build(%{"request" => request, "response" => response} = json, provider, folder, scenario) do
    url = URI.parse(request["url"])

    %{
      provider: provider,
      model: model_id(json, provider, folder),
      scenario: scenario,
      url: url,
      status: response["status"],
      content_type: content_type(response["headers"]),
      chunks: chunks(json)
    }
  end

  defp model_id(%{"model_spec" => spec}, provider, _folder) when is_binary(spec),
    do: String.replace_prefix(spec, provider <> ":", "")

  # The older recordings only have the name of the folder
  defp model_id(json, provider, folder) do
    known = provider |> String.to_existing_atom() |> LLMDB.models() |> Enum.map(& &1.id)

    Enum.find(known, &(slug(&1) == folder)) || body(json["request"])["model"] ||
      List.last(Regex.run(~r{/models/([^/:]+)}, json["request"]["url"]))
  end

  defp slug(id) do
    id |> String.downcase() |> String.replace(~r/[^a-z0-9]+/, "_") |> String.trim("_")
  end

  # Some older recordings have the JSON inside another `canonical_json`
  defp body(%{"canonical_json" => %{"canonical_json" => body} = outer}) when map_size(outer) == 1,
    do: decode(body)

  defp body(%{"canonical_json" => body}), do: decode(body)
  defp body(%{"body" => %{"b64" => body}}), do: body |> Base.decode64!() |> decode()

  defp decode(body) when is_binary(body), do: Jason.decode!(body)
  defp decode(body), do: body

  defp content_type(headers) do
    headers
    |> Enum.find_value("application/json", fn
      {name, value} -> if String.downcase(name) == "content-type", do: value
      [name, value] -> if String.downcase(name) == "content-type", do: value
    end)
    |> List.wrap()
    |> hd()
  end

  defp chunks(%{"chunks" => [_ | _] = chunks}), do: Enum.map(chunks, &Base.decode64!(&1["b64"]))
  defp chunks(%{"response" => %{"body" => %{"b64" => body}}}), do: [Base.decode64!(body)]
  defp chunks(%{"response" => %{"body" => body}}) when is_binary(body), do: [body]
  defp chunks(%{"response" => %{"body" => body}}), do: [Jason.encode!(body)]

  defmodule Buffered do
    @moduledoc "Sends the other requests of a test to its replay server, as an adapter of Req."

    @spec run(Req.Request.t()) :: {Req.Request.t(), Req.Response.t() | Exception.t()}
    def run(%Req.Request{url: url} = request) do
      port = Blackboex.ReqLLMFixtures.port()
      local = %{url | scheme: "http", host: "127.0.0.1", port: port, authority: nil}

      request
      |> Req.Request.put_header("x-replay-url", URI.to_string(url))
      |> Map.replace!(:url, local)
      |> Req.Finch.run()
    end
  end

  defmodule Redirect do
    @moduledoc """
    Sends the streaming requests of a test to its replay server.

    It refuses every other one, so no test can reach a real provider.
    """
    @behaviour ReqLLM.FinchRequestAdapter

    @impl true
    # A server of the test itself: see `Blackboex.FakeProvider`
    def call(request) do
      if request.port in Blackboex.FakeProvider.ports(), do: request, else: replay(request)
    end

    defp replay(request) do
      # ReqLLM builds the request in a process that the test started
      case Blackboex.ReqLLMFixtures.port() do
        nil -> raise "a test tried to reach #{request.host}: use ReqLLMFixtures.replay/1"
        port -> to_server(request, port)
      end
    end

    defp to_server(request, port) do
      query = if request.query in [nil, ""], do: "", else: "?" <> request.query
      url = "#{request.scheme}://#{request.host}#{request.path}#{query}"

      %{
        request
        | scheme: :http,
          host: "127.0.0.1",
          port: port,
          headers: [{"x-replay-url", url} | request.headers]
      }
    end
  end

  defmodule Server do
    @moduledoc false
    @behaviour Plug

    import Plug.Conn

    @impl true
    def init(options), do: options

    @impl true
    def call(conn, {test, pick}) do
      {:ok, body, conn} = read_body(conn, length: 1_000_000)
      [url] = get_req_header(conn, "x-replay-url")
      recording = pick.(conn.request_path)

      send(
        test,
        {:llm_request, %{url: url, headers: Map.new(conn.req_headers), body: Jason.decode!(body)}}
      )

      conn =
        conn
        |> put_resp_header("content-type", recording.content_type)
        |> send_chunked(recording.status)

      Enum.reduce(recording.chunks, conn, fn bytes, conn ->
        {:ok, conn} = chunk(conn, bytes)
        conn
      end)
    end
  end
end
