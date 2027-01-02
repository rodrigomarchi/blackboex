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

  @doc "The reason as a sentence. `names` has the names of the steps, by id, for a person."
  @spec sentence(term(), %{String.t() => String.t()}) :: String.t()
  def sentence(reason, names \\ %{})
  def sentence(reason, _names) when is_binary(reason), do: reason
  def sentence(:no_start_node, _names), do: "there is no start step"
  def sentence(:multiple_start_nodes, _names), do: "there is more than one start step"
  def sentence(:no_end_node, _names), do: "there is no end step"

  def sentence({:missing_env, name}, _names),
    do: "the project has no env var #{name}. Create it in the Settings of the project"

  def sentence({:cycle_detected, id}, names),
    do: "the steps go around in a circle, at #{names[id] || id}"

  def sentence({:orphan_nodes, ids}, names),
    do: "nothing connects the start step to #{Enum.map_join(ids, ", ", &(names[&1] || &1))}"

  def sentence(errors, names) when is_list(errors) do
    Enum.map_join(errors, "; ", fn {id, field, reason} ->
      if name = names[id],
        do: "in the step “#{name}”, #{reason}",
        else: "#{id}.#{field}: #{reason}"
    end)
  end

  def sentence(reason, _names), do: inspect(reason)
end
