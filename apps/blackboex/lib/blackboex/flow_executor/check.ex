defmodule Blackboex.FlowExecutor.Check do
  @moduledoc """
  Whether a definition can run: its structure, how the steps are connected, and the code in them.
  The reason is a sentence, for a person and for the model that wrote the flow.
  """

  alias Blackboex.FlowExecutor.BlackboexFlow
  alias Blackboex.FlowExecutor.CodeValidator
  alias Blackboex.FlowExecutor.DefinitionParser

  @spec run(map()) :: :ok | {:error, String.t()}
  def run(definition) do
    with :ok <- BlackboexFlow.validate(definition),
         {:ok, parsed} <- DefinitionParser.parse(definition),
         :ok <- CodeValidator.validate_flow(parsed) do
      :ok
    else
      {:error, reason} -> {:error, sentence(reason)}
    end
  end

  defp sentence(reason) when is_binary(reason), do: reason
  defp sentence(:no_start_node), do: "there is no start step"
  defp sentence(:multiple_start_nodes), do: "there is more than one start step"
  defp sentence(:no_end_node), do: "there is no end step"
  defp sentence({:cycle_detected, id}), do: "the steps go around in a circle, at #{id}"

  defp sentence({:orphan_nodes, ids}),
    do: "nothing connects the start step to #{Enum.join(ids, ", ")}"

  defp sentence(errors) when is_list(errors),
    do: Enum.map_join(errors, "; ", fn {id, field, reason} -> "#{id}.#{field}: #{reason}" end)

  defp sentence(reason), do: inspect(reason)
end
