defmodule Blackboex.FlowAgent do
  @moduledoc """
  Public entry point for the Flow AI agent. Thin facade over the unified agent
  runtime: `start/3` delegates to `Blackboex.Agents.Engine.start/5` with the
  `Blackboex.Agents.Adapters.Flow` adapter, which decides generate/edit,
  authorizes (org ownership + definition-size pre-flight), persists via
  `Blackboex.AgentConversations`, and runs the existing
  `FlowAgent.DefinitionPipeline` (edit → definition JSON, or explain → answer).
  """

  alias Blackboex.Agents.Adapters.Flow, as: FlowAdapter
  alias Blackboex.Agents.Engine
  alias Blackboex.Flows.Flow

  @type scope :: %{optional(:organization) => map(), optional(:user) => map()}

  @spec start(Flow.t(), scope(), term(), keyword()) ::
          {:ok, Oban.Job.t()}
          | {:error,
             :invalid_message
             | :empty_message
             | :message_too_long
             | :unauthorized
             | :agent_busy
             | :definition_too_large
             | :definition_invalid
             | :planning_unsupported
             | term()}
  def start(%Flow{} = flow, scope, message, opts \\ []) do
    Engine.start(FlowAdapter, flow, scope, message, opts)
  end
end
