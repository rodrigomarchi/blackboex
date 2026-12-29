defmodule Blackboex.FlowExecutor.Nodes.Delegate do
  @moduledoc """
  The failure callbacks of the steps that wrap another node (`BranchGate`, `SkipCondition`):
  the wrapped node (`:impl`, with `:impl_options`) decides, when it has the callback.

  `use Blackboex.FlowExecutor.Nodes.Delegate` makes the module a `Reactor.Step` with these
  callbacks. The module only has to write `run/3`.
  """

  @doc false
  defmacro __using__(_opts) do
    quote do
      use Reactor.Step

      @impl true
      defdelegate compensate(reason, arguments, context, options), to: unquote(__MODULE__)

      @impl true
      defdelegate backoff(reason, arguments, context, options), to: unquote(__MODULE__)

      @impl true
      defdelegate undo(value, arguments, context, options), to: unquote(__MODULE__)
    end
  end

  @spec run(Reactor.inputs(), Reactor.context(), keyword()) :: {:ok, map()} | {:error, any()}
  def run(arguments, context, options),
    do: options[:impl].run(arguments, context, options[:impl_options] || [])

  @spec compensate(any(), Reactor.inputs(), Reactor.context(), keyword()) :: :ok | :retry
  def compensate(reason, arguments, context, options),
    do: call(:compensate, reason, arguments, context, options, :ok)

  @spec backoff(any(), Reactor.inputs(), Reactor.context(), keyword()) :: :now | pos_integer()
  def backoff(reason, arguments, context, options),
    do: call(:backoff, reason, arguments, context, options, :now)

  @spec undo(any(), Reactor.inputs(), Reactor.context(), keyword()) :: :ok | {:error, any()}
  def undo(value, arguments, context, options),
    do: call(:undo, value, arguments, context, options, :ok)

  defp call(callback, first, arguments, context, options, default) do
    impl = Keyword.fetch!(options, :impl)

    if function_exported?(impl, callback, 4),
      do: apply(impl, callback, [first, arguments, context, options[:impl_options] || []]),
      else: default
  end
end
