defmodule Blackboex.FlowExecutor.Ai.Writing do
  @moduledoc """
  The answer of an AI step while the model writes it, for who waits for the flow.

  Each message has all the text until now, so it does not matter if one is lost, or if somebody
  starts to look in the middle. The answer that counts is always the one of the execution.
  """

  alias Blackboex.FlowExecutor.Nodes
  alias Blackboex.FlowExecutor.ParsedFlow

  # How often a person sees more text
  @every_ms 100

  @doc """
  The ids of the AI steps whose text is the answer of the flow: after them there is only an End, and
  it gives that text. A person cannot see what another step still has to change.
  """
  @spec steps(ParsedFlow.t()) :: [String.t()]
  def steps(%ParsedFlow{nodes: nodes, edges: edges}) do
    nodes_by_id = Map.new(nodes, &{&1.id, &1})
    next = Enum.group_by(edges, & &1.source, &nodes_by_id[&1.target])

    for %{type: :ai, id: id} = node <- nodes,
        after_it = next[id] || [],
        after_it != [] and Enum.all?(after_it, &gives?(&1, node)),
        do: id
  end

  defp gives?(%{type: :end, data: %{"response_mapping" => [mapping]}}, node) do
    {_module, options} = Nodes.fetch(node)
    mapping["state_variable"] == options[:state_key]
  end

  defp gives?(%{type: :end, data: data}, _node), do: data["response_mapping"] in [nil, []]
  defp gives?(_step, _node), do: false

  @doc "Who calls it gets `{:writing, execution_id, text}`, and `{:answered, execution_id}` at the end."
  @spec subscribe(Ecto.UUID.t()) :: :ok | {:error, term()}
  def subscribe(execution_id),
    do: Phoenix.PubSub.subscribe(Blackboex.PubSub, topic(execution_id))

  @spec say(Ecto.UUID.t(), String.t()) :: :ok
  def say(execution_id, text) do
    Phoenix.PubSub.broadcast(
      Blackboex.PubSub,
      topic(execution_id),
      {:writing, execution_id, text}
    )
  end

  @doc "The flow ended, well or not, and its answer is in the database."
  @spec ended(Ecto.UUID.t()) :: :ok
  def ended(execution_id),
    do: Phoenix.PubSub.broadcast(Blackboex.PubSub, topic(execution_id), {:answered, execution_id})

  @doc "Gets each piece of a text, in the process that calls the model, and says it from time to time."
  @spec sink(Ecto.UUID.t()) :: (String.t() -> :ok)
  def sink(execution_id) do
    Process.put(__MODULE__, {"", now() - @every_ms})

    fn piece ->
      {text, said_at} = Process.get(__MODULE__)
      text = text <> piece

      if now() - said_at >= @every_ms do
        say(execution_id, text)
        Process.put(__MODULE__, {text, now()})
      else
        Process.put(__MODULE__, {text, said_at})
      end

      :ok
    end
  end

  defp now, do: System.monotonic_time(:millisecond)
  defp topic(execution_id), do: "writing:#{execution_id}"
end
