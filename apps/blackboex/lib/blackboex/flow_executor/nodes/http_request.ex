defmodule Blackboex.FlowExecutor.Nodes.HttpRequest do
  @moduledoc """
  Runs HTTP Request nodes.

  Calls an external HTTP endpoint with optional interpolation of `{{state.key}}`
  and `{{input.key}}` placeholders in the URL, headers, and body template.

  Supports bearer, basic, and API-key authentication. Retries automatically on
  timeouts and 5xx responses via `compensate/4` and `backoff/4`.
  """

  @behaviour Blackboex.FlowExecutor.Node

  alias Blackboex.FlowExecutor.Node

  @impl true
  @spec run(Node.arguments(), Node.context(), keyword()) :: {:ok, map()} | {:error, String.t()}
  def run(arguments, context, options) do
    %{input: input, state: state} = arguments

    method =
      options
      |> Keyword.fetch!(:method)
      |> String.downcase()
      |> String.to_existing_atom()

    url = options |> Keyword.fetch!(:url) |> interpolate_url(input, state)

    headers =
      options
      |> Keyword.get(:headers, %{})
      |> interpolate_map(input, state)

    body_template = Keyword.get(options, :body_template, "")
    timeout_ms = Keyword.get(options, :timeout_ms, 10_000)
    expected_status = Keyword.get(options, :expected_status, [200, 201])
    auth_type = Keyword.get(options, :auth_type, "none")
    auth_config = Keyword.get(options, :auth_config, %{})

    headers =
      headers |> apply_auth(auth_type, auth_config) |> put_idempotency_key(method, context)

    body = if body_template != "", do: interpolate(body_template, input, state), else: nil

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
          new_state = Map.put(state, "http_response", result)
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
        %{input: input, state: state} = arguments
        execute_undo_request(config, input, state, options)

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

  @spec execute_undo_request(map(), any(), map(), keyword()) :: :ok
  defp execute_undo_request(config, input, state, options) do
    method =
      config
      |> Map.get("method", "DELETE")
      |> String.downcase()
      |> String.to_existing_atom()

    url = config |> Map.get("url", "") |> interpolate_url(input, state)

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
  # Private — interpolation
  # ---------------------------------------------------------------------------

  @spec interpolate_url(String.t(), any(), map()) :: String.t()
  defp interpolate_url(template, input, state) when is_binary(template) do
    Regex.replace(~r/\{\{(\w+)\.(\w+)\}\}/, template, fn _, scope, key ->
      resolve_placeholder(scope, key, input, state) |> URI.encode_www_form()
    end)
  end

  @spec interpolate(String.t(), any(), map()) :: String.t()
  defp interpolate(template, input, state) when is_binary(template) do
    Regex.replace(~r/\{\{(\w+)\.(\w+)\}\}/, template, fn _, scope, key ->
      resolve_placeholder(scope, key, input, state)
    end)
  end

  @spec interpolate_map(map(), any(), map()) :: map()
  defp interpolate_map(headers, input, state) when is_map(headers) do
    Map.new(headers, fn {k, v} -> {k, interpolate(v, input, state)} end)
  end

  @spec resolve_placeholder(String.t(), String.t(), any(), map()) :: String.t()
  defp resolve_placeholder("state", key, _input, state) when is_map(state) do
    state |> Map.get(key, "") |> to_string()
  end

  defp resolve_placeholder("input", key, input, _state) when is_map(input) do
    input |> Map.get(key, "") |> to_string()
  end

  defp resolve_placeholder(_scope, _key, _input, _state), do: ""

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
