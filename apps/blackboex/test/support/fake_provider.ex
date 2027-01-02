defmodule Blackboex.FakeProvider do
  @moduledoc """
  A provider of AI on this computer, with the protocol of OpenAI. It does what the recorded answers
  cannot: it stops in the middle, takes too long, says nothing, or refuses.

  The whole path of Blackboex runs: the integration, ReqLLM, HTTP, streaming, usage and errors.
  Use `Blackboex.ReqLLMFixtures` to test what a real provider sends.
  """

  alias Blackboex.LLM

  @type answer ::
          {:text, String.t()}
          | {:length, String.t()}
          | {:cut, String.t()}
          | {:drop, String.t()}
          | {:slow, pos_integer(), answer()}
          | {:silent, String.t(), pos_integer()}
          | {:status, pos_integer()}
          | {:status, pos_integer(), [{String.t(), String.t()}]}
          | {:object, map()}
          | {:tool, String.t(), map()}
          | {:vectors, [[number()]]}

  @doc """
  Starts the provider and makes it the active integration of the project.

  It gives the answers in order, and then repeats the last one. A function takes the body of the
  request and returns the answer. The test gets each request as `{:provider_request, body}`.
  `options` are the ones of the integration, as text.

  The client is the same for all the processes, so the test cannot be `async`.
  """
  @spec fake_provider(map(), [answer()] | (map() -> answer()), map()) :: struct()
  def fake_provider(project, answers, options \\ %{}) do
    use_real_client()
    {:ok, queue} = Agent.start_link(fn -> answers end)

    server =
      ExUnit.Callbacks.start_supervised!(
        {Bandit,
         plug: {__MODULE__.Server, {self(), queue}}, port: 0, ip: :loopback, startup_log: false},
        id: make_ref()
      )

    {:ok, {_address, port}} = ThousandIsland.listener_info(server)
    Application.put_env(:blackboex, __MODULE__, [port | ports()])

    {:ok, integration} =
      LLM.create_integration(project, %{
        "provider" => "vllm",
        "model" => "fake",
        "base_url" => "http://127.0.0.1:#{port}/v1",
        "credentials" => %{"api_key" => "fake-key"},
        "options" =>
          Map.merge(
            %{"input_price" => "1", "output_price" => "2", "output_limit" => "4000"},
            options
          )
      })

    {:ok, active} = LLM.activate_integration(integration)
    active
  end

  defp use_real_client do
    before = Application.get_env(:blackboex, :llm_client)
    Application.put_env(:blackboex, :llm_client, Blackboex.LLM.ReqLLMClient)

    ExUnit.Callbacks.on_exit(fn ->
      Application.put_env(:blackboex, :llm_client, before)
      Application.delete_env(:blackboex, __MODULE__)
    end)
  end

  @doc "The ports of the providers of this test, the only ones that streaming can reach."
  @spec ports() :: [:inet.port_number()]
  def ports, do: Application.get_env(:blackboex, __MODULE__, [])

  @doc "How many requests came since the last time that the test asked."
  @spec requests() :: [map()]
  def requests do
    receive do
      {:provider_request, body} -> [body | requests()]
    after
      0 -> []
    end
  end

  defmodule Server do
    @moduledoc false
    @behaviour Plug

    import Plug.Conn

    @impl true
    def init(options), do: options

    @impl true
    def call(conn, {test, queue}) do
      {:ok, body, conn} = read_body(conn, length: 10_000_000)
      body = Jason.decode!(body)
      send(test, {:provider_request, body})
      answer(conn, next(queue, body), body)
    end

    defp next(queue, body) do
      case Agent.get_and_update(queue, &pop/1) do
        fun when is_function(fun, 1) -> fun.(body)
        answer -> answer
      end
    end

    defp pop([last]), do: {last, [last]}
    defp pop([next | rest]), do: {next, rest}
    defp pop(fun), do: {fun, fun}

    defp answer(conn, {:slow, ms, answer}, body) do
      Process.sleep(ms)
      answer(conn, answer, body)
    end

    defp answer(conn, {:status, status}, body), do: answer(conn, {:status, status, []}, body)

    defp answer(conn, {:status, status, headers}, _body) do
      error = %{error: %{message: "the secret detail of the provider", type: "error"}}
      json(merge_resp_headers(conn, headers), status, error)
    end

    defp answer(conn, {:object, object}, body) do
      # ReqLLM asks for an object with a tool or with a format, as the model allows
      case body["tools"] do
        [%{"function" => %{"name" => name}} | _] -> answer(conn, {:tool, name, object}, body)
        _format -> answer(conn, {:text, Jason.encode!(object)}, body)
      end
    end

    defp answer(conn, {:vectors, vectors}, _body) do
      data =
        for {vector, index} <- Enum.with_index(vectors), do: %{index: index, embedding: vector}

      usage = %{prompt_tokens: 1000, total_tokens: 1000}
      json(conn, 200, %{object: "list", model: "fake", data: data, usage: usage})
    end

    defp answer(conn, {:tool, name, arguments}, body) do
      call = %{
        index: 0,
        id: "call_#{System.unique_integer([:positive])}",
        type: "function",
        function: %{name: name, arguments: Jason.encode!(arguments)}
      }

      reply(conn, body, %{role: "assistant", content: nil, tool_calls: [call]}, "tool_calls")
    end

    defp answer(conn, {:text, text}, body), do: reply(conn, body, message(text), "stop")
    defp answer(conn, {:length, text}, body), do: reply(conn, body, message(text), "length")

    # Without streaming a connection that drops brings nothing
    defp answer(conn, {:cut, text}, %{"stream" => true}), do: start(conn, message(text))
    defp answer(_conn, {:cut, _text}, _body), do: raise("the connection drops")

    # The network fails, and not only the answer
    defp answer(conn, {:drop, text}, %{"stream" => true}) do
      start(conn, message(text))
      raise "the connection drops"
    end

    defp answer(conn, {:silent, text, ms}, %{"stream" => true}) do
      conn = start(conn, message(text))
      Process.sleep(ms)
      finish(conn, "stop")
    end

    defp message(text), do: %{role: "assistant", content: text}

    defp reply(conn, %{"stream" => true}, message, reason),
      do: conn |> start(message) |> finish(reason)

    defp reply(conn, _body, message, reason) do
      json(conn, 200, %{
        id: "1",
        object: "chat.completion",
        model: "fake",
        choices: [%{index: 0, finish_reason: reason, message: message}],
        usage: usage()
      })
    end

    defp start(conn, message) do
      conn
      |> put_resp_content_type("text/event-stream")
      |> send_chunked(200)
      |> event(message, nil)
    end

    defp finish(conn, reason) do
      conn = event(conn, %{}, reason)
      write(conn, "data: #{Jason.encode!(%{choices: [], usage: usage()})}\n\ndata: [DONE]\n\n")
    end

    defp event(conn, delta, reason) do
      choice = %{index: 0, delta: delta, finish_reason: reason}
      data = %{id: "1", object: "chat.completion.chunk", model: "fake", choices: [choice]}
      write(conn, "data: #{Jason.encode!(data)}\n\n")
    end

    # The client can be gone
    defp write(conn, text) do
      case chunk(conn, text) do
        {:ok, conn} -> conn
        {:error, _closed} -> conn
      end
    end

    defp usage, do: %{prompt_tokens: 1000, completion_tokens: 500, total_tokens: 1500}

    defp json(conn, status, body) do
      conn |> put_resp_content_type("application/json") |> send_resp(status, Jason.encode!(body))
    end
  end
end
