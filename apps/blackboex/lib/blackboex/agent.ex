defmodule Blackboex.Agent do
  @moduledoc """
  Public entry point for the API AI agent (code generation + editing). Thin
  facade over the unified agent runtime: `start_generation/3` and `start_edit/3`
  delegate to `Blackboex.Agents.Engine.start/5` with the
  `Blackboex.Agents.Adapters.Api` adapter. Product-wise there is one API agent
  flow: change the API. The historical `start_generation/3` entry point is kept
  as a compatibility alias, but it enqueues the same `:edit` run as
  `start_edit/3`. The API pipeline reads the current files, plans the target
  artifact, and produces a reviewable proposal.

  Preserves the historical contract: returns `{:ok, api_id}` (not the Oban job),
  and flips `Api.generation_status` to `"generating"` on a successful agent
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
          | :api_not_found
          | term()

  @spec start_generation(Api.t(), scope(), term()) :: {:ok, String.t()} | {:error, error()}
  def start_generation(%Api{} = api, scope, description) do
    start(api, scope, description, :edit)
  end

  @spec start_edit(Api.t(), scope(), term()) :: {:ok, String.t()} | {:error, error()}
  def start_edit(%Api{} = api, scope, instruction) do
    start(api, scope, instruction, :edit)
  end

  @doc """
  Drafts a reviewable plan for an API change before implementing. API plans now
  execute through the same `:edit` change flow regardless of whether the API is
  blank or already has code. Returns `{:ok, api_id}`; does NOT flip
  `generation_status` (no code is written until the plan is approved).
  """
  @spec start_plan(Api.t(), scope(), term(), :generation | :edit) ::
          {:ok, String.t()} | {:error, error() | :planning_unsupported}
  def start_plan(%Api{} = api, scope, message, _run_type \\ :edit) do
    case Engine.start(ApiAdapter, api, scope, message, mode: :plan, run_type: :edit) do
      {:ok, _job} -> {:ok, api.id}
      {:error, _reason} = error -> error
    end
  end

  defp start(api, scope, message, run_type) do
    case Apis.get_api(api.organization_id, api.id) do
      nil ->
        {:error, :api_not_found}

      %Api{} = api ->
        do_start(api, scope, message, run_type)
    end
  end

  defp do_start(api, scope, message, run_type) do
    case Engine.start(ApiAdapter, api, scope, message, run_type: run_type) do
      {:ok, _job} ->
        with :ok <- mark_agent_started(api) do
          {:ok, api.id}
        end

      {:error, _reason} = error ->
        error
    end
  end

  defp mark_agent_started(api) do
    case Apis.update_api(api, %{generation_status: "generating"}) do
      {:ok, _api} -> :ok
      {:error, reason} -> {:error, reason}
    end
  rescue
    Ecto.StaleEntryError -> {:error, :api_not_found}
  end
end
