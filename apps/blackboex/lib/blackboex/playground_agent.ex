defmodule Blackboex.PlaygroundAgent do
  @moduledoc """
  Public entry point for the Playground AI agent. Thin facade over the unified
  agent runtime: `start/3` delegates to `Blackboex.Agents.Engine` with the
  `Blackboex.Agents.Adapters.Playground` adapter, which decides generate/edit,
  authorizes, persists via `Blackboex.AgentConversations`, and runs the existing
  `PlaygroundAgent.CodePipeline`.
  """

  alias Blackboex.Agents.Adapters.Playground, as: PlaygroundAdapter
  alias Blackboex.Agents.Engine
  alias Blackboex.Playgrounds.Playground

  @type scope :: %{optional(:organization) => map(), optional(:user) => map()}

  @spec start(Playground.t(), scope(), term(), keyword()) ::
          {:ok, Oban.Job.t()}
          | {:error,
             :invalid_message
             | :empty_message
             | :message_too_long
             | :unauthorized
             | :agent_busy
             | :planning_unsupported
             | term()}
  def start(%Playground{} = playground, scope, message, opts \\ []) do
    Engine.start(PlaygroundAdapter, playground, scope, message, opts)
  end
end
