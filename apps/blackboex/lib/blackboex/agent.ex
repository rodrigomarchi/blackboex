defmodule Blackboex.Agent do
  @moduledoc """
  Public entry point of the AI agent that changes APIs, over `Blackboex.Agents.Engine` with the
  `Blackboex.Agents.Adapters.Api` adapter. There is one flow: read the current files, plan the
  change, write it, and give the person a proposal to review.

  Returns `{:ok, api_id}`, and the API becomes `"generating"` so the list and the editor show it.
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

  @doc "Changes the code of the API as `instruction` says."
  @spec start_edit(Api.t(), scope(), term()) :: {:ok, String.t()} | {:error, error()}
  def start_edit(%Api{} = api, scope, instruction) do
    case Apis.get_api(api.organization_id, api.id) do
      nil -> {:error, :api_not_found}
      %Api{} = api -> start(api, scope, instruction)
    end
  end

  @doc """
  Writes a plan of the change for the person to review. No code is written until the plan is
  approved, so `generation_status` stays the same.
  """
  @spec start_plan(Api.t(), scope(), term()) ::
          {:ok, String.t()} | {:error, error() | :planning_unsupported}
  def start_plan(%Api{} = api, scope, message) do
    case Engine.start(ApiAdapter, api, scope, message, mode: :plan) do
      {:ok, _job} -> {:ok, api.id}
      {:error, _reason} = error -> error
    end
  end

  defp start(api, scope, message) do
    case Engine.start(ApiAdapter, api, scope, message) do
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
