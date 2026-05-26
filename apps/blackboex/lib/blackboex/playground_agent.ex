defmodule Blackboex.PlaygroundAgent do
  @moduledoc """
  The PlaygroundAgent context. Orchestrates AI-powered chat that generates or
  edits the code of a Playground.

  Entry point `start/3` validates the plan's LLM generation quota, picks
  between generate/edit based on whether the playground already has code, and
  enqueues an Oban job (`KickoffWorker`) that sets up persistence and starts
  the `Session` GenServer.
  """

  alias Blackboex.PlaygroundAgent.KickoffWorker
  alias Blackboex.Playgrounds.Playground

  @max_message_chars 10_000

  @type scope :: %{optional(:organization) => map(), optional(:user) => map()}

  @spec start(Playground.t(), scope(), term()) ::
          {:ok, Oban.Job.t()}
          | {:error,
             :invalid_message
             | :empty_message
             | :message_too_long
             | :unauthorized
             | :agent_busy
             | term()}
  def start(%Playground{} = playground, scope, message) do
    with {:ok, message} <- normalize_message(message),
         :ok <- authorize(playground, scope) do
      do_start(playground, scope, message)
    end
  end

  defp normalize_message(message) when is_binary(message) do
    case String.trim(message) do
      "" -> {:error, :empty_message}
      trimmed -> validate_message_size(trimmed)
    end
  end

  defp normalize_message(_message), do: {:error, :invalid_message}

  defp validate_message_size(message) when byte_size(message) > @max_message_chars,
    do: {:error, :message_too_long}

  defp validate_message_size(message), do: {:ok, message}

  defp do_start(playground, scope, message) do
    with {:ok, user_id} <- scope_user_id(scope) do
      run_type = if String.trim(playground.code || "") == "", do: "generate", else: "edit"

      args = %{
        "playground_id" => playground.id,
        "organization_id" => playground.organization_id,
        "project_id" => playground.project_id,
        "user_id" => user_id,
        "run_type" => run_type,
        "trigger_message" => message,
        "code_before" => playground.code || ""
      }

      args
      |> KickoffWorker.new()
      |> Oban.insert()
      |> normalize_insert_result()
    end
  end

  defp normalize_insert_result({:ok, %Oban.Job{conflict?: true}}), do: {:error, :agent_busy}
  defp normalize_insert_result(other), do: other

  defp authorize(%Playground{organization_id: playground_org_id}, %{organization: %{id: org_id}})
       when not is_nil(org_id) and playground_org_id == org_id,
       do: :ok

  defp authorize(_playground, _scope), do: {:error, :unauthorized}

  defp scope_user_id(%{user: %{id: id}}) when not is_nil(id), do: {:ok, id}
  defp scope_user_id(%{user_id: id}) when not is_nil(id), do: {:ok, id}
  defp scope_user_id(_scope), do: {:error, :unauthorized}
end
