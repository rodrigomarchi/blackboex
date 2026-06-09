defmodule Blackboex.Agent do
  @moduledoc """
  Public entry point for the API AI agent (code generation + editing). Thin
  facade over the unified agent runtime: `start_generation/3` and `start_edit/3`
  delegate to `Blackboex.Agents.Engine.start/5` with the
  `Blackboex.Agents.Adapters.Api` adapter (generate-vs-edit passed via
  `run_type`), which authorizes, persists via `Blackboex.AgentConversations`, and
  runs the existing multi-file `Agent.CodePipeline`.

  Preserves the historical contract: returns `{:ok, api_id}` (not the Oban job),
  and flips `Api.generation_status` to `"generating"` on a successful generation
  enqueue so the API list/editor reflects in-flight work immediately.
  """

  alias Blackboex.Accounts.Scope
  alias Blackboex.Agents.Adapters.Api, as: ApiAdapter
  alias Blackboex.Agents.Engine
  alias Blackboex.Apis
  alias Blackboex.Apis.Api

  @type scope :: Scope.t() | %{optional(:user) => map(), optional(:organization) => map()}

  @type error ::
          :invalid_message
          | :empty_message
          | :message_too_long
          | :unauthorized
          | :agent_busy
          | term()

  @spec start_generation(Api.t(), scope(), term()) :: {:ok, String.t()} | {:error, error()}
  def start_generation(%Api{} = api, scope, description) do
    start(api, scope, description, :generation)
  end

  @spec start_edit(Api.t(), scope(), term()) :: {:ok, String.t()} | {:error, error()}
  def start_edit(%Api{} = api, scope, instruction) do
    start(api, scope, instruction, :edit)
  end

  @doc """
  Drafts a reviewable plan for an API change before implementing. `run_type`
  picks what the approval will run (`:edit` for an existing API, `:generation`
  for a fresh one). Returns `{:ok, api_id}`; does NOT flip `generation_status`
  (no code is written until the plan is approved).
  """
  @spec start_plan(Api.t(), scope(), term(), :generation | :edit) ::
          {:ok, String.t()} | {:error, error() | :planning_unsupported}
  def start_plan(%Api{} = api, scope, message, run_type \\ :edit) do
    case Engine.start(ApiAdapter, api, scope, message, mode: :plan, run_type: run_type) do
      {:ok, _job} -> {:ok, api.id}
      {:error, _reason} = error -> error
    end
  end

  defp start(api, scope, message, run_type) do
    case Engine.start(ApiAdapter, api, scope, message, run_type: run_type) do
      {:ok, _job} ->
        if run_type == :generation do
          Apis.update_api(api, %{generation_status: "generating"})
        end

        {:ok, api.id}

      {:error, _reason} = error ->
        error
    end
  end
end
