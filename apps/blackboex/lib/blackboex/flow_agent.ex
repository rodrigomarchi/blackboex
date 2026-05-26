defmodule Blackboex.FlowAgent do
  @moduledoc """
  The FlowAgent context. Orchestrates AI-powered chat that creates or edits
  the definition of a Flow.

  Entry point `start/3` validates org ownership and the plan's LLM generation
  quota, picks between generate/edit based on whether the flow already has a
  definition, and enqueues an Oban job (`KickoffWorker`) that sets up
  persistence and starts the `Session` GenServer.
  """

  alias Blackboex.FlowAgent.KickoffWorker
  alias Blackboex.Flows.Flow

  @max_message_chars 10_000
  # Serialized flow definitions above this size are rejected before the LLM
  # call — otherwise a legitimately large flow can burn significant tokens on
  # every edit request.
  @max_definition_bytes 100_000

  @type scope :: %{optional(:organization) => map(), optional(:user) => map()}

  @spec start(Flow.t(), scope(), term()) ::
          {:ok, Oban.Job.t()}
          | {:error,
             :invalid_message
             | :empty_message
             | :message_too_long
             | :forbidden
             | :agent_busy
             | :limit_exceeded
             | :definition_too_large
             | :definition_invalid
             | term()}
  def start(%Flow{} = flow, scope, message) do
    with {:ok, message} <- normalize_message(message) do
      maybe_start(flow, scope, message)
    end
  end

  defp normalize_message(message) when is_binary(message) do
    case String.trim(message) do
      "" -> {:error, :empty_message}
      trimmed -> {:ok, trimmed}
    end
  end

  defp normalize_message(_message), do: {:error, :invalid_message}

  defp maybe_start(_flow, _scope, trimmed) when byte_size(trimmed) > @max_message_chars do
    {:error, :message_too_long}
  end

  defp maybe_start(flow, scope, trimmed) do
    with :ok <- authorize(flow, scope),
         {:ok, user_id} <- scope_user_id(scope),
         :ok <- check_definition_size(flow.definition) do
      run_type = if empty_definition?(flow.definition), do: "generate", else: "edit"

      args = %{
        "flow_id" => flow.id,
        "organization_id" => flow.organization_id,
        "project_id" => flow.project_id,
        "user_id" => user_id,
        "run_type" => run_type,
        "trigger_message" => trimmed,
        "definition_before" => flow.definition || %{}
      }

      args
      |> KickoffWorker.new()
      |> Oban.insert()
      |> normalize_insert_result()
    end
  end

  defp normalize_insert_result({:ok, %Oban.Job{conflict?: true}}), do: {:error, :agent_busy}
  defp normalize_insert_result(other), do: other

  defp check_definition_size(nil), do: :ok
  defp check_definition_size(def) when def == %{}, do: :ok

  defp check_definition_size(definition) when is_map(definition) do
    case Jason.encode(definition) do
      {:ok, json} when byte_size(json) <= @max_definition_bytes -> :ok
      {:ok, _json} -> {:error, :definition_too_large}
      {:error, _} -> {:error, :definition_invalid}
    end
  end

  defp authorize(flow, %{organization: %{id: org_id}}) when not is_nil(org_id) do
    if flow.organization_id == org_id, do: :ok, else: {:error, :forbidden}
  end

  defp authorize(_flow, _scope), do: {:error, :forbidden}

  defp empty_definition?(nil), do: true
  defp empty_definition?(def) when def == %{}, do: true
  defp empty_definition?(%{"nodes" => []}), do: true
  defp empty_definition?(_), do: false

  defp scope_user_id(%{user: %{id: id}}) when not is_nil(id), do: {:ok, id}
  defp scope_user_id(%{user_id: id}) when not is_nil(id), do: {:ok, id}
  defp scope_user_id(_), do: {:error, :forbidden}
end
