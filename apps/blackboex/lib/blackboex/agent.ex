defmodule Blackboex.Agent do
  @moduledoc """
  The Agent context. Orchestrates AI-powered code generation and editing.

  Provides the public entry points for starting agent generation and edit jobs.
  Internally delegates to `Agent.KickoffWorker` for Oban job enqueueing and
  `Agent.Session` for stateful pipeline execution.
  """

  alias Blackboex.Accounts.Scope
  alias Blackboex.Agent.KickoffWorker
  alias Blackboex.Apis
  alias Blackboex.Apis.Api

  @max_message_chars 10_000

  @type scope :: Scope.t() | %{optional(:user) => map(), optional(:organization) => map()}

  @spec start_generation(Api.t(), scope(), term()) ::
          {:ok, String.t()}
          | {:error,
             :invalid_message
             | :empty_message
             | :message_too_long
             | :unauthorized
             | :agent_busy
             | term()}
  def start_generation(%Api{} = api, scope, description) do
    start(api, scope, description, "generation")
  end

  @spec start_edit(Api.t(), scope(), term()) ::
          {:ok, String.t()}
          | {:error,
             :invalid_message
             | :empty_message
             | :message_too_long
             | :unauthorized
             | :agent_busy
             | term()}
  def start_edit(%Api{} = api, scope, instruction) do
    start(api, scope, instruction, "edit")
  end

  defp start(api, scope, message, run_type) do
    with {:ok, message} <- normalize_message(message),
         :ok <- authorize(api, scope),
         {:ok, user_id} <- fetch_user_id(scope) do
      enqueue(api, user_id, run_type, message)
    end
  end

  defp enqueue(api, user_id, run_type, message) do
    args = %{
      "api_id" => api.id,
      "organization_id" => api.organization_id,
      "project_id" => api.project_id,
      "user_id" => user_id,
      "run_type" => run_type,
      "trigger_message" => message
    }

    case args |> KickoffWorker.new() |> Oban.insert() do
      {:ok, %Oban.Job{conflict?: true}} ->
        {:error, :agent_busy}

      {:ok, _job} ->
        mark_generation_started(api, run_type)
        {:ok, api.id}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp normalize_message(message) when is_binary(message) do
    case String.trim(message) do
      "" ->
        {:error, :empty_message}

      trimmed ->
        if String.length(trimmed) > @max_message_chars do
          {:error, :message_too_long}
        else
          {:ok, trimmed}
        end
    end
  end

  defp normalize_message(_message), do: {:error, :invalid_message}

  defp authorize(%Api{organization_id: api_org_id}, %{organization: %{id: scope_org_id}})
       when not is_nil(scope_org_id) and api_org_id == scope_org_id,
       do: :ok

  defp authorize(_api, _scope), do: {:error, :unauthorized}

  defp fetch_user_id(%{user: %{id: user_id}}) when not is_nil(user_id), do: {:ok, user_id}
  defp fetch_user_id(%{user_id: user_id}) when not is_nil(user_id), do: {:ok, user_id}
  defp fetch_user_id(_scope), do: {:error, :unauthorized}

  defp mark_generation_started(api, "generation") do
    Apis.update_api(api, %{generation_status: "generating"})
    :ok
  end

  defp mark_generation_started(_api, _run_type), do: :ok
end
