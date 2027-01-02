defmodule Blackboex.FlowExecutor.Node do
  @moduledoc """
  What a node type implements. `FlowExecutor.Runner` calls it.

  Arguments are the output of the previous node (`:input`) and the state of the flow. Both
  are JSON values. `:project_id` is there for `Template`, which gives the address of a file. The
  context has:

  - `:execution_id`, `:node_id` and `:node_execution_id`
  - `:organization_id`, `:project_id` and `:user_id`, the owner of the flow
  - `:env`, the env vars of the project
  - `:request`, the headers and the query of the webhook that started the flow, or `nil`
  - `:depth`, how many flows are above this one
  - `:chat`, whether the flow answers a person in a chat, and `:writes`, the ids of the AI steps
    whose text that person reads while the model writes it
  """

  # `result` is what the node returned, only in its undo
  @type arguments :: %{
          required(:input) => term(),
          required(:state) => map(),
          optional(:project_id) => Ecto.UUID.t(),
          optional(:result) => term()
        }
  @type context :: map()
  @type result :: %{
          required(:output) => term(),
          required(:state) => map(),
          optional(:branch) => non_neg_integer()
        }

  @doc """
  Runs the node. `{:wait, options}` stops the branch. The options say until when:

  - `:event_type`: a webhook with that type arrives. Its payload is the output of the node
  - `:waits_on`: one of these approvals or executions of other flows ends. The node runs again
  - `:timeout_ms`: that time passes
  """
  @callback run(arguments(), context(), keyword()) ::
              {:ok, result()}
              | {:error, term()}
              | {:wait,
                 %{
                   optional(:event_type) => String.t() | nil,
                   optional(:waits_on) => [Ecto.UUID.t()],
                   optional(:timeout_ms) => pos_integer()
                 }}

  @doc "Whether the node can work if it runs again after this error. Without it, it never retries."
  @callback retry?(reason :: term()) :: boolean()

  @doc "Reverts a node that completed, when the flow fails later. `result` is its output."
  @callback undo(result :: term(), arguments(), context(), keyword()) :: :ok | {:error, term()}

  @optional_callbacks retry?: 1, undo: 4
end
