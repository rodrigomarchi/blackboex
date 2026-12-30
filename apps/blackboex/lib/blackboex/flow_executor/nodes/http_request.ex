defmodule Blackboex.FlowExecutor.Nodes.HttpRequest do
  @moduledoc """
  Runs HTTP Request nodes.

  Calls an external HTTP endpoint. The URL, the headers and the body can have placeholders
  (`FlowExecutor.Template`).

  A `GET` has no body. In the others it is a text, one file (`body_file`), or a form with fields
  and files (`body_parts`). An answer that is not a text, such as an image or a PDF, becomes a file
  of the project, and `body` has its reference.

  Supports bearer, basic, and API-key authentication. `NodeRunner` tries again after timeouts
  and 5xx responses.
  """

  @behaviour Blackboex.FlowExecutor.Node

  alias Blackboex.Files
  alias Blackboex.Files.ContentType
  alias Blackboex.FlowExecutor.Node
  alias Blackboex.FlowExecutor.Template

  @impl true
  @spec run(Node.arguments(), Node.context(), keyword()) :: {:ok, map()} | {:error, String.t()}
  def run(arguments, context, options) do
    method =
      options
      |> Keyword.fetch!(:method)
      |> String.downcase()
      |> String.to_existing_atom()

    url = options |> Keyword.fetch!(:url) |> Template.render(arguments, &URI.encode_www_form/1)

    headers =
      options
      |> Keyword.get(:headers, %{})
      |> Map.new(fn {name, value} -> {name, Template.render(value, arguments)} end)

    timeout_ms = Keyword.get(options, :timeout_ms, 10_000)
    expected_status = Keyword.get(options, :expected_status, [200, 201])
    auth_type = Keyword.get(options, :auth_type, "none")
    auth_config = Keyword.get(options, :auth_config, %{})

    headers =
      headers |> apply_auth(auth_type, auth_config) |> put_idempotency_key(method, context)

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
      {:ok, %Req.Response{status: status, headers: resp_headers, body: resp_body}} ->
        duration = System.monotonic_time(:millisecond) - start_time

        result = %{
          "status" => status,
          "headers" => Map.new(resp_headers),
          "duration_ms" => duration
        }

        if status in expected_status,
          do: answer(result, resp_body, req_opts[:url], arguments, context),
          else:
            {:error, "HTTP #{status}: unexpected status (expected #{inspect(expected_status)})"}

      {:error, %Req.TransportError{reason: :timeout}} ->
        {:error, "HTTP request timed out after #{req_opts[:receive_timeout]}ms"}

      {:error, reason} ->
        {:error, "HTTP request failed: #{inspect(reason)}"}
    end
  end

  @impl true
  @spec undo(any(), Node.arguments(), Node.context(), keyword()) :: :ok
  def undo(_value, arguments, _context, options) do
    case Keyword.get(options, :undo_config) do
      nil ->
        :ok

      config when is_map(config) and map_size(config) > 0 ->
        execute_undo_request(config, arguments, options)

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
    type = headers |> Map.get("content-type", []) |> List.first("") |> media_type()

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
    disposition = headers |> Map.get("content-disposition", []) |> List.first("")

    name =
      case Regex.run(~r/filename="?([^";]+)"?/, disposition) do
        [_all, name] -> name
        nil -> (URI.parse(url).path || "") |> Path.basename() |> URI.decode()
      end

    name = if name == "", do: "file", else: name
    extension = type |> MIME.extensions() |> List.first()
    if Path.extname(name) == "" and extension, do: "#{name}.#{extension}", else: name
  end

  # ---------------------------------------------------------------------------
  # Private — undo
  # ---------------------------------------------------------------------------

  @spec execute_undo_request(map(), Node.arguments(), keyword()) :: :ok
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
        headers: [],
        receive_timeout: Keyword.get(options, :timeout_ms, 10_000)
      ]

    case request(req_opts) do
      {:ok, _response} -> :ok
      {:error, _reason} -> :ok
    end
  end

  # ---------------------------------------------------------------------------
  # Private — auth
  # ---------------------------------------------------------------------------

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
      template -> {:ok, [body: Template.render(template, arguments)]}
    end
  end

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

  @spec request(keyword()) :: {:ok, Req.Response.t()} | {:error, Exception.t()}
  defp request(options) do
    # `NodeRunner` retries, so Req must not
    [retry: false]
    |> Keyword.merge(options)
    |> Keyword.merge(Application.get_env(:blackboex, :flow_http_options, []))
    |> Req.request()
  end
end
