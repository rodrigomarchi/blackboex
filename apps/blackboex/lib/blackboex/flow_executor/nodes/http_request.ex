defmodule Blackboex.FlowExecutor.Nodes.HttpRequest do
  @moduledoc """
  Runs HTTP Request nodes.

  Calls an external HTTP endpoint. The URL, the headers and the body can have placeholders
  (`FlowExecutor.Template`).

  A `GET` has no body. In the others it is a text, one file (`body_file`), or a form with fields
  and files (`body_parts`). An answer that is not a text, such as an image or a PDF, becomes a file
  of the project, and `body` has its reference.

  An address of the private network is refused (`Blackboex.Network`), also in a redirect.

  Supports bearer, basic, and API-key authentication. `NodeRunner` tries again after timeouts
  and 5xx responses.
  """

  @behaviour Blackboex.FlowExecutor.Node

  alias Blackboex.Files
  alias Blackboex.Files.ContentType
  alias Blackboex.FlowExecutor.Node
  alias Blackboex.FlowExecutor.Template
  alias Blackboex.Network

  @impl true
  @spec run(Node.arguments(), Node.context(), keyword()) :: {:ok, map()} | {:error, String.t()}
  def run(arguments, context, options) do
    method =
      options
      |> Keyword.fetch!(:method)
      |> String.downcase()
      |> String.to_existing_atom()

    url = options |> Keyword.fetch!(:url) |> Template.render(arguments, &URI.encode_www_form/1)

    timeout_ms = Keyword.get(options, :timeout_ms, 10_000)
    expected_status = Keyword.get(options, :expected_status, [])
    headers = options |> headers(arguments) |> put_idempotency_key(method, context)

    with {:ok, body} <- body(body_type(method, options), options, arguments, context) do
      # The type of a file does not replace one that the person wrote
      {type, body} = Keyword.pop(body, :type)

      headers =
        if type, do: Map.merge(%{"content-type" => type}, downcase(headers)), else: headers

      send_request(
        [method: method, url: url, headers: Map.to_list(headers), receive_timeout: timeout_ms] ++
          body,
        arguments,
        context,
        expected_status
      )
    end
  end

  defp send_request(req_opts, arguments, context, expected_status) do
    start_time = System.monotonic_time(:millisecond)

    case request(req_opts) do
      {:ok, url, %{status: status, headers: resp_headers, body: resp_body}} ->
        duration = System.monotonic_time(:millisecond) - start_time

        result = %{
          "status" => status,
          "headers" =>
            Map.new(resp_headers, fn {name, values} -> {name, Enum.join(values, ", ")} end),
          "duration_ms" => duration
        }

        if success?(status, expected_status),
          do: answer(result, resp_body, url, arguments, context),
          else: {:error, refused(status, expected_status, resp_body)}

      {:error, error} ->
        {:error, no_answer(error, req_opts)}
    end
  end

  defp success?(status, []), do: status in 200..299
  defp success?(status, expected), do: status in expected

  # The answer says what was wrong, and nobody can see it anywhere else
  defp refused(status, expected, body) do
    expected = if expected == [], do: "a 2xx", else: Enum.join(expected, " or ")
    text = if is_binary(body), do: body, else: Jason.encode!(body)
    said = if text != "" and String.valid?(text), do: ". It said: #{String.slice(text, 0, 300)}"
    "HTTP #{status}: the step expected #{expected}#{said}"
  end

  defp no_answer(%Req.TransportError{reason: :timeout}, options),
    do: "HTTP request timed out: no answer in #{seconds(options[:receive_timeout])} seconds"

  # Not a failure of the call, so it is not tried again
  defp no_answer(%Network.Refused{message: message}, _options), do: message

  defp no_answer(error, options),
    do: "HTTP request failed: #{failure(error, URI.parse(options[:url]).host)}"

  defp seconds(ms) when rem(ms, 1000) == 0, do: div(ms, 1000)
  defp seconds(ms), do: ms / 1000

  defp failure(%Req.TransportError{reason: :nxdomain}, host), do: "#{host} does not exist"
  defp failure(%Req.TransportError{reason: :econnrefused}, host), do: "#{host} does not answer"
  defp failure(%{__exception__: true} = error, _host), do: Exception.message(error)

  @impl true
  @spec undo(any(), Node.arguments(), Node.context(), keyword()) :: :ok | {:error, String.t()}
  def undo(value, arguments, _context, options) do
    case Keyword.get(options, :undo_config) do
      nil ->
        :ok

      config when is_map(config) and map_size(config) > 0 ->
        execute_undo_request(config, Map.put(arguments, :result, value), options)

      _ ->
        :ok
    end
  end

  @impl true
  @spec retry?(term()) :: boolean()
  def retry?("HTTP request timed out" <> _rest), do: true
  def retry?("HTTP request failed" <> _rest), do: true
  def retry?("HTTP 408" <> _rest), do: true
  def retry?("HTTP 429" <> _rest), do: true
  def retry?("HTTP 5" <> _rest), do: true
  def retry?(_reason), do: false

  # ---------------------------------------------------------------------------
  # Private — answer
  # ---------------------------------------------------------------------------

  defp answer(result, body, url, arguments, context) do
    with {:ok, body} <- readable(body, result["headers"], url, context) do
      result = Map.put(result, "body", body)
      {:ok, %{output: result, state: Map.put(arguments.state, "http_response", result)}}
    end
  end

  # Data and texts go on. Anything else is a file
  defp readable(body, headers, url, context) when is_binary(body) and body != "" do
    type = headers |> Map.get("content-type", "") |> media_type()

    if data?(type) and String.valid?(body),
      do: {:ok, body},
      else: store(body, file_name(headers, url, type), context)
  end

  defp readable(body, _headers, _url, _context), do: {:ok, body}

  defp store(body, name, context) do
    upload = %Files.Upload{name: name, content: body}

    case Files.store(context.project_id, upload, %{source: "flow"}) do
      {:ok, file} -> {:ok, Files.reference(file)}
      {:error, problem} -> {:error, "the file #{name} #{problem}"}
    end
  end

  defp media_type(header), do: header |> String.split(";") |> hd() |> String.trim()

  defp data?(type) do
    type in ["", "application/x-www-form-urlencoded", "application/javascript"] or
      ContentType.text?(type) or String.ends_with?(type, ["+json", "+xml"])
  end

  # The name that the server gives, or the end of the address
  defp file_name(headers, url, type) do
    disposition = headers |> Map.get("content-disposition", "")

    name =
      case Regex.run(~r/filename="?([^";]+)"?/, disposition) do
        [_all, name] -> name
        nil -> (url.path || "") |> Path.basename() |> URI.decode()
      end

    name = if name == "", do: "file", else: name
    extension = type |> MIME.extensions() |> List.first()
    if Path.extname(name) == "" and extension, do: "#{name}.#{extension}", else: name
  end

  # ---------------------------------------------------------------------------
  # Private — undo
  # ---------------------------------------------------------------------------

  @spec execute_undo_request(map(), Node.arguments(), keyword()) ::
          :ok | {:error, String.t()}
  defp execute_undo_request(config, arguments, options) do
    method =
      config
      |> Map.get("method", "DELETE")
      |> String.downcase()
      |> String.to_existing_atom()

    url = config |> Map.get("url", "") |> Template.render(arguments, &URI.encode_www_form/1)

    req_opts =
      [
        method: method,
        url: url,
        headers: options |> headers(arguments) |> Map.to_list(),
        receive_timeout: Keyword.get(options, :timeout_ms, 10_000)
      ]

    case request(req_opts) do
      {:ok, _url, %{status: status}} when status in 200..299 -> :ok
      {:ok, _url, %{status: status, body: body}} -> {:error, refused(status, [], body)}
      {:error, error} -> {:error, no_answer(error, req_opts)}
    end
  end

  # ---------------------------------------------------------------------------
  # Private — auth
  # ---------------------------------------------------------------------------

  defp headers(options, arguments) do
    (options[:headers] || %{})
    |> Map.new(fn {name, value} -> {name, Template.render(value, arguments)} end)
    |> apply_auth(options[:auth_type] || "none", options[:auth_config] || %{})
  end

  @spec apply_auth(map(), String.t(), map()) :: map()
  defp apply_auth(headers, "bearer", %{"token" => token}) do
    Map.put(headers, "authorization", "Bearer #{token}")
  end

  defp apply_auth(headers, "basic", %{"username" => user, "password" => pass}) do
    encoded = Base.encode64("#{user}:#{pass}")
    Map.put(headers, "authorization", "Basic #{encoded}")
  end

  defp apply_auth(headers, "api_key", %{"key_name" => name, "key_value" => value}) do
    Map.put(headers, name, value)
  end

  defp apply_auth(headers, _auth_type, _auth_config), do: headers

  # ---------------------------------------------------------------------------
  # Private — request building helpers
  # ---------------------------------------------------------------------------

  # A repeated request (a retry, or a node that a deploy interrupted) has the same key, so an
  # API that knows this header does not act twice
  @spec put_idempotency_key(map(), atom(), Node.context()) :: map()
  defp put_idempotency_key(headers, method, %{execution_id: execution_id, node_id: node_id})
       when method in [:post, :patch] do
    if Enum.any?(headers, fn {name, _value} -> String.downcase(name) == "idempotency-key" end),
      do: headers,
      else: Map.put(headers, "idempotency-key", "#{execution_id}-#{node_id}")
  end

  defp put_idempotency_key(headers, _method, _context), do: headers

  defp body_type(:get, _options), do: "none"
  defp body_type(_method, options), do: options[:body_type] || "text"

  defp body("none", _options, _arguments, _context), do: {:ok, []}

  defp body("file", options, arguments, context) do
    with {:ok, file, content} <- read_file(options[:body_file], arguments, context),
         do: {:ok, [body: content, type: file.content_type]}
  end

  defp body("form", options, arguments, context) do
    options[:body_parts]
    |> Enum.reduce_while({:ok, []}, fn part, {:ok, parts} ->
      case part(part, arguments, context) do
        {:ok, part} -> {:cont, {:ok, [part | parts]}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, parts} -> {:ok, [form_multipart: Enum.reverse(parts)]}
      error -> error
    end
  end

  defp body(_text, options, arguments, _context) do
    case options[:body_template] do
      template when template in [nil, ""] -> {:ok, []}
      template -> {:ok, template |> String.trim_leading() |> text_body(arguments)}
    end
  end

  # JSON says that it is JSON. A text has the type that the person writes in the headers
  defp text_body(<<first, _rest::binary>> = template, arguments) when first in [?{, ?[] do
    body = Template.render_json(template, arguments)

    if match?({:ok, _data}, Jason.decode(body)),
      do: [body: body, type: "application/json"],
      else: [body: body]
  end

  defp text_body(template, arguments), do: [body: Template.render(template, arguments)]

  defp part(%{"name" => name, "value" => template}, arguments, context) do
    case Template.value(template, arguments) do
      %{"file_id" => _id} ->
        with {:ok, file, content} <- read_file(template, arguments, context),
             do: {:ok, {name, {content, filename: file.name, content_type: file.content_type}}}

      _text ->
        {:ok, {name, Template.render(template, arguments)}}
    end
  end

  defp read_file(template, arguments, context) do
    with %{"file_id" => id} <- Template.value(template, arguments),
         %{} = file <- Files.get(context.project_id, id),
         {:ok, content} <- Files.read(file) do
      {:ok, file, content}
    else
      {:error, problem} -> {:error, problem}
      _no_file -> {:error, "there is no file in #{template}"}
    end
  end

  defp downcase(headers),
    do: Map.new(headers, fn {name, value} -> {String.downcase(name), value} end)

  # With the address that answered, after the redirects
  @spec request(keyword()) :: {:ok, URI.t(), Req.Response.t()} | {:error, Exception.t()}
  defp request(options) do
    # `NodeRunner` retries, so Req must not
    [retry: false]
    |> Keyword.merge(options)
    |> Keyword.merge(Application.get_env(:blackboex, :flow_http_options, []))
    |> Req.new()
    |> Network.guard()
    |> Req.run()
    |> case do
      {request, %Req.Response{} = response} -> {:ok, request.url, response}
      {_request, error} -> {:error, error}
    end
  end
end
