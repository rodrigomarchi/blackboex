defmodule Blackboex.Interfaces.Result do
  @moduledoc "How the flow that a person started is, in the words of the page that they see."

  alias Blackboex.FlowExecutions.FlowExecution

  @type t :: :running | :waiting | :failed | {:done, term()}

  @spec of(FlowExecution.t()) :: t()
  def of(%{status: "completed", output: output}), do: {:done, output}
  def of(%{status: "failed"}), do: :failed
  def of(%{status: "halted"}), do: :waiting
  def of(_pending_or_running), do: :running

  @doc "The text to read, when the output is only one. `nil` when it is data."
  @spec text(term()) :: String.t() | nil
  def text(text) when is_binary(text), do: text

  def text(%{} = output) when map_size(output) == 1 do
    [value] = Map.values(output)
    if is_binary(value), do: value
  end

  def text(_data), do: nil
end
