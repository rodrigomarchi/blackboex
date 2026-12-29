defmodule Blackboex.FlowExecutor.Node do
  @moduledoc """
  What a node type implements. `FlowExecutor.Runner` calls it.

  Arguments are the output of the previous node (`:input`) and the state of the flow. Both
  are JSON values. The context has:

  - `:execution_id` and `:node_id`
  - `:organization_id` and `:project_id`
  - `:env`, the env vars of the project
  - `:depth`, how many flows are above this one
  """

  @type arguments :: %{input: term(), state: map()}
  @type context :: map()
  @type result :: %{
          required(:output) => term(),
          required(:state) => map(),
          optional(:branch) => non_neg_integer()
        }

  @doc """
  Runs the node. `{:wait, options}` stops the branch until an event arrives: a webhook with
  that `:event_type`, or the end of a sub-flow. After `:timeout_ms` the flow continues.
  """
  @callback run(arguments(), context(), keyword()) ::
              {:ok, result()}
              | {:error, term()}
              | {:wait,
                 %{
                   required(:event_type) => String.t() | nil,
                   optional(:timeout_ms) => pos_integer()
                 }}

  @doc "Whether the node can work if it runs again after this error. Without it, it never retries."
  @callback retry?(reason :: term()) :: boolean()

  @doc "Reverts a node that completed, when the flow fails later. `result` is its output."
  @callback undo(result :: term(), arguments(), context(), keyword()) :: :ok

  @optional_callbacks retry?: 1, undo: 4
end
