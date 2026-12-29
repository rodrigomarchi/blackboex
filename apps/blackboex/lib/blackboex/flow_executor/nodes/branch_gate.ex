defmodule Blackboex.FlowExecutor.Nodes.BranchGate do
  @moduledoc """
  Reactor step that acts as a gate for condition branches.

  When a node is directly downstream of a Condition node, it is wrapped in a
  BranchGate step. The BranchGate checks whether the incoming input is the
  branch-skipped sentinel. If so, it returns the sentinel immediately without
  running the real node logic. If not, it delegates to the real node implementation.

  This centralises all `__branch_skipped__` handling in one place, keeping
  individual node implementations free of sentinel awareness.

  Options (required):
    - `:impl` — the real node step module (e.g. `ElixirCode`, `EndNode`)
    - `:impl_options` — keyword list of options forwarded to the impl's `run/3`
  """

  use Blackboex.FlowExecutor.Nodes.Delegate

  alias Blackboex.FlowExecutor.Nodes.Delegate
  alias Blackboex.FlowExecutor.Nodes.Helpers

  @impl true
  @spec run(Reactor.inputs(), Reactor.context(), keyword()) :: {:ok, map()} | {:error, any()}
  def run(arguments, context, options) do
    {input, state} = Helpers.extract_input_and_state(arguments)

    if input == :__branch_skipped__ do
      {:ok, %{output: :__branch_skipped__, state: state}}
    else
      Delegate.run(arguments, context, options)
    end
  end
end
