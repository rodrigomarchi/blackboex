defmodule Blackboex.FlowExecutor.Nodes.HttpRequest do
  @moduledoc """
  Runs HTTP Request nodes.

  Calls an external HTTP endpoint. The URL, the headers and the body can have placeholders
  (`FlowExecutor.Template`).

  Supports bearer, basic, and API-key authentication. `NodeRunner` tries again after timeouts
  and 5xx responses.
  """

  @behaviour Blackboex.FlowExecutor.Node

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

    body_template = Keyword.get(options, :body_template, "")
    timeout_ms = Keyword.get(options, :timeout_ms, 10_000)
    expected_status = Keyword.get(options, :expected_status, [200, 201])
    auth_type = Keyword.get(options, :auth_type, "none")
    auth_config = Keyword.get(options, :auth_config, %{})

    headers =
      headers |> apply_auth(auth_type, auth_config) |> put_idempotency_key(method, context)

    body = if body_template != "", do: Template.render(body_template, arguments), else: nil

    req_opts =
      [
        method: method,
        url: url,
        headers: Map.to_list(headers),
        receive_timeout: timeout_ms
      ]
      |> maybe_put_body(body)

    start_time = System.monotonic_time(:millisecond)

    case request(req_opts) do
      {:ok, %Req.Response{status: status, headers: resp_headers, body: resp_body}} ->
        duration = System.monotonic_time(:millisecond) - start_time

        result = %{
          "status" => status,
          "headers" => Map.new(resp_headers),
          "body" => resp_body,
          "duration_ms" => duration
        }

        if status in expected_status do
          new_state = Map.put(arguments.state, "http_response", result)
          {:ok, %{output: result, state: new_state}}
        else
          {:error, "HTTP #{status}: unexpected status (expected #{inspect(expected_status)})"}
        end

      {:error, %Req.TransportError{reason: :timeout}} ->
        {:error, "HTTP request timed out after #{timeout_ms}ms"}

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

  @spec maybe_put_body(keyword(), String.t() | nil) :: keyword()
  defp maybe_put_body(opts, nil), do: opts
  defp maybe_put_body(opts, body), do: Keyword.put(opts, :body, body)

  @spec request(keyword()) :: {:ok, Req.Response.t()} | {:error, Exception.t()}
  defp request(options) do
    # `NodeRunner` retries, so Req must not
    [retry: false]
    |> Keyword.merge(options)
    |> Keyword.merge(Application.get_env(:blackboex, :flow_http_options, []))
    |> Req.request()
  end
end
