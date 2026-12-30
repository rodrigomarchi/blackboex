defmodule Blackboex.FlowExecutor.Nodes do
  @moduledoc "The module that runs each node type, with its options from the definition."

  alias Blackboex.FlowExecutor.ParsedNode

  alias Blackboex.FlowExecutor.Nodes.{
    Ai,
    Approval,
    Condition,
    Debug,
    Delay,
    ElixirCode,
    EndNode,
    Fail,
    ForEach,
    HttpRequest,
    Knowledge,
    Start,
    SubFlow,
    Table,
    WebhookWait
  }

  @spec fetch(ParsedNode.t()) :: {module(), keyword()}
  def fetch(%ParsedNode{type: :start, data: data}),
    do: {Start, payload_schema: data["payload_schema"], state_schema: data["state_schema"]}

  def fetch(%ParsedNode{type: :elixir_code, data: data}) do
    {ElixirCode,
     code: data["code"] || "",
     undo_code: data["undo_code"],
     timeout_ms: positive(data["timeout_ms"], 5_000)}
  end

  def fetch(%ParsedNode{type: :condition, data: data}) do
    {Condition,
     expression: data["expression"] || "0", timeout_ms: positive(data["timeout_ms"], 5_000)}
  end

  def fetch(%ParsedNode{type: :end, data: data}) do
    {EndNode,
     response_schema: data["response_schema"], response_mapping: data["response_mapping"]}
  end

  def fetch(%ParsedNode{type: :http_request, data: data}) do
    {HttpRequest,
     method: Map.get(data, "method", "GET"),
     url: Map.get(data, "url", ""),
     headers: Map.get(data, "headers", %{}),
     body_type: text(data["body_type"], "text"),
     body_template: Map.get(data, "body_template", ""),
     body_file: text(data["body_file"], ""),
     body_parts: data["body_parts"] || [],
     timeout_ms: positive(data["timeout_ms"], 10_000),
     max_retries: Map.get(data, "max_retries", 3),
     auth_type: Map.get(data, "auth_type", "none"),
     auth_config: Map.get(data, "auth_config", %{}),
     expected_status: Map.get(data, "expected_status", [200, 201]),
     undo_config: data["undo_config"]}
  end

  def fetch(%ParsedNode{type: :delay, data: data}) do
    {Delay,
     duration_ms: positive(data["duration_ms"], 1_000),
     max_duration_ms: positive(data["max_duration_ms"], 60_000)}
  end

  def fetch(%ParsedNode{type: :sub_flow, data: data}) do
    {SubFlow,
     flow_id: data["flow_id"] || "",
     input_mapping: data["input_mapping"] || %{},
     timeout_ms: positive(data["timeout_ms"], 30_000)}
  end

  def fetch(%ParsedNode{type: :for_each, data: data}) do
    {ForEach,
     source_expression: Map.get(data, "source_expression", ""),
     body_code: Map.get(data, "body_code", ""),
     item_variable: Map.get(data, "item_variable", "item"),
     accumulator: Map.get(data, "accumulator", "results"),
     batch_size: Map.get(data, "batch_size", 10),
     timeout_ms: positive(data["timeout_ms"], 5_000)}
  end

  def fetch(%ParsedNode{type: :webhook_wait, data: data}) do
    {WebhookWait,
     event_type: Map.get(data, "event_type", ""),
     timeout_ms: positive(data["timeout_ms"], 3_600_000)}
  end

  def fetch(%ParsedNode{type: :debug, data: data}) do
    {Debug,
     expression: data["expression"],
     log_level: log_level(data["log_level"]),
     state_key: Map.get(data, "state_key", "debug"),
     timeout_ms: positive(data["timeout_ms"], 5_000)}
  end

  def fetch(%ParsedNode{type: :fail, data: data}) do
    {Fail,
     message: Map.get(data, "message", ""),
     include_state: Map.get(data, "include_state", false),
     timeout_ms: positive(data["timeout_ms"], 5_000)}
  end

  def fetch(%ParsedNode{type: :ai, data: data}) do
    {
      Ai,
      # A provider that limits the calls takes some seconds to accept another one
      instructions: data["instructions"] || "",
      tools: data["tools"] || [],
      answer_fields: if(data["answer_format"] == "fields", do: data["answer_fields"]),
      max_turns: positive(data["max_turns"], 10),
      state_key: text(data["state_key"], "ai"),
      max_retries: 6
    }
  end

  def fetch(%ParsedNode{type: :approval, data: data}) do
    link_flow_id = text(data["link_flow_id"], nil)

    {
      Approval,
      # An address that anybody can open does not work forever
      title: text(data["title"], "Approval"),
      message: data["message"] || "",
      link_flow_id: link_flow_id,
      expires_in_hours: positive(data["expires_in_hours"], if(link_flow_id, do: 72))
    }
  end

  def fetch(%ParsedNode{type: :table, data: data}) do
    {Table,
     table_id: data["table_id"] || "",
     operation: text(data["operation"], "find"),
     filters: data["filters"] || [],
     values: data["values"] || %{},
     result: data["result"],
     sort: text(data["sort"], nil),
     sort_direction: data["sort_direction"],
     limit: positive(data["limit"], 100),
     insert_missing: data["insert_missing"] == true,
     undo: data["undo"] == true,
     state_key: text(data["state_key"], "table")}
  end

  def fetch(%ParsedNode{type: :knowledge, data: data}) do
    {Knowledge,
     collection_id: data["collection_id"] || "",
     query: data["query"] || "",
     limit: positive(data["limit"], 5),
     state_key: text(data["state_key"], "knowledge")}
  end

  @doc "Whether the node reaches something outside the flow, or waits for someone."
  @spec external?(ParsedNode.t()) :: boolean()
  def external?(%ParsedNode{type: type, data: data}),
    do: calls_outside?(type, data) or type in [:approval, :webhook_wait]

  @doc """
  Whether the node changes or calls something outside the flow. To read a table changes nothing;
  without the `data` of the node, a table counts.
  """
  @spec calls_outside?(atom() | String.t(), map() | nil) :: boolean()
  def calls_outside?(type, data \\ nil)

  def calls_outside?(type, data) when type in [:table, "table"],
    do: data == nil or data["operation"] not in [nil, "", "find"]

  def calls_outside?(type, _data), do: to_string(type) in ~w(http_request ai sub_flow)

  @doc "Whether the node reverts what it did when the flow fails later."
  @spec undoes?(ParsedNode.t()) :: boolean()
  def undoes?(%ParsedNode{data: %{"undo_code" => code}}) when is_binary(code),
    do: String.trim(code) != ""

  def undoes?(%ParsedNode{data: %{"undo_config" => %{} = config}}), do: config != %{}
  def undoes?(%ParsedNode{type: :table, data: data}), do: data["undo"] == true
  def undoes?(_node), do: false

  @doc "Whether two nodes do the same. The name and the place on the canvas do not matter."
  @spec same?(ParsedNode.t() | nil, ParsedNode.t() | nil) :: boolean()
  def same?(%ParsedNode{type: type} = one, %ParsedNode{type: type} = other),
    do: Map.delete(one.data, "name") == Map.delete(other.data, "name")

  def same?(_one, _other), do: false

  defp text(value, _default) when is_binary(value) and value != "", do: value
  defp text(_value, default), do: default

  defp log_level("debug"), do: :debug
  defp log_level("warning"), do: :warning
  defp log_level(_level), do: :info

  # The editor saves numbers as text
  defp positive(value, _default) when is_integer(value) and value > 0, do: value

  defp positive(value, default) when is_binary(value) do
    case Integer.parse(value) do
      {number, _rest} when number > 0 -> number
      _not_positive -> default
    end
  end

  defp positive(_value, default), do: default
end
