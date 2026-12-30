defmodule Blackboex.FlowExecutor.Nodes.Start do
  @moduledoc """
  The Start node.
  Receives the flow payload and passes it through as the first output.

  Options (from node data via Nodes):
    - `payload_schema` — validates incoming payload against schema
    - `state_schema` — initializes state variables from schema initial values

  A flow that a webhook started has its headers and query in `state["request"]`.
  """

  @behaviour Blackboex.FlowExecutor.Node

  alias Blackboex.FlowExecutor.Node
  alias Blackboex.FlowExecutor.SchemaValidator

  @impl true
  @spec run(Node.arguments(), Node.context(), keyword()) :: {:ok, map()} | {:error, String.t()}
  def run(arguments, context, options) do
    payload = arguments.input
    payload_schema = Keyword.get(options, :payload_schema)
    state_schema = Keyword.get(options, :state_schema)

    with :ok <- validate_payload(payload, payload_schema) do
      {:ok, %{output: payload, state: state_schema |> build_state() |> put_request(context)}}
    end
  end

  defp validate_payload(_payload, nil), do: :ok
  defp validate_payload(_payload, []), do: :ok

  defp validate_payload(payload, schema) do
    case SchemaValidator.validate_payload(payload, schema) do
      {:ok, _} -> :ok
      {:error, errors} -> {:error, format_errors(errors)}
    end
  end

  defp put_request(state, %{request: %{} = request}), do: Map.put(state, "request", request)
  defp put_request(state, _context), do: state

  defp build_state(nil), do: %{}
  defp build_state([]), do: %{}
  defp build_state(schema), do: SchemaValidator.build_initial_state(schema)

  defp format_errors(errors) do
    details = Enum.map_join(errors, "; ", fn e -> "#{e.field} #{e.message}" end)
    "Payload validation failed: #{details}"
  end
end
