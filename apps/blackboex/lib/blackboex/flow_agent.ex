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
  alias Blackboex.FlowAgent.Fix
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

  # ── Fix with AI ─────────────────────────────────────────────

  @doc "Asks the agent to fix the flow of an execution that failed. See `FlowAgent.Fix`."
  @spec fix(Blackboex.FlowExecutions.FlowExecution.t(), scope()) ::
          {:ok, Oban.Job.t()} | {:error, term()}
  defdelegate fix(execution, scope), to: Fix, as: :start

  @doc "The request to fix an execution, as the chat shows it."
  @spec fix_message(Blackboex.FlowExecutions.FlowExecution.t()) :: String.t()
  defdelegate fix_message(execution), to: Fix, as: :message

  @spec test_fix(Blackboex.FlowExecutions.FlowExecution.t(), map()) ::
          {:ok, Blackboex.FlowExecutions.FlowExecution.t()} | {:error, term()}
  defdelegate test_fix(execution, definition), to: Fix, as: :test

  @spec review_fix(Blackboex.ArtifactProposals.ArtifactProposal.t()) :: Fix.review() | nil
  defdelegate review_fix(proposal), to: Fix, as: :review
end
