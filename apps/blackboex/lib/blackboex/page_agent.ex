defmodule Blackboex.PageAgent do
  @moduledoc """
  Public entry point for the Page AI agent. Thin facade over the unified agent
  runtime: `start/3` delegates to `Blackboex.Agents.Engine` with the
  `Blackboex.Agents.Adapters.Page` adapter, which decides generate/edit,
  authorizes (org ownership), persists via `Blackboex.AgentConversations`, and
  runs the existing `PageAgent.ContentPipeline`.
  """

  alias Blackboex.Agents.Adapters.Page, as: PageAdapter
  alias Blackboex.Agents.Engine
  alias Blackboex.Pages.Page

  @type scope :: %{optional(:organization) => map(), optional(:user) => map()}

  @spec start(Page.t(), scope(), term(), keyword()) ::
          {:ok, Oban.Job.t()}
          | {:error,
             :invalid_message
             | :empty_message
             | :message_too_long
             | :unauthorized
             | :agent_busy
             | :planning_unsupported
             | term()}
  def start(%Page{} = page, scope, message, opts \\ []) do
    Engine.start(PageAdapter, page, scope, message, opts)
  end
end
