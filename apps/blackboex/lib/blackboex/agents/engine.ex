defmodule Blackboex.Agents.Engine do
  @moduledoc """
  Public entry point that every agent family facade delegates to. Validates the
  message, authorizes via the adapter, resolves the user, asks the adapter for the
  run_type + variant `input`, and enqueues the unified `Agents.KickoffWorker`.

  Replaces the bespoke `do_start`/authorize/enqueue body of each `<agent>.ex`.
  """

  alias Blackboex.Agents.KickoffWorker

  @max_message_chars 10_000

  @type adapter :: module()
  @type subject :: struct()
  @type scope :: map()

  @spec start(adapter(), subject(), scope(), term(), keyword()) ::
          {:ok, Oban.Job.t()}
          | {:error,
             :invalid_message
             | :empty_message
             | :message_too_long
             | :unauthorized
             | :agent_busy
             | term()}
  def start(adapter, subject, scope, message, opts \\ []) do
    with {:ok, message} <- normalize_message(message, opts),
         :ok <- adapter.authorize(:start, scope, subject),
         {:ok, user_id} <- scope_user_id(scope) do
      enqueue(adapter, subject, user_id, message, opts)
    end
  end

  defp enqueue(adapter, subject, user_id, message, opts) do
    %{run_type: run_type, input: input} = adapter.build_run_args(subject, message, opts)

    args = %{
      "adapter" => to_string(adapter),
      "subject_type" => to_string(adapter.subject_type()),
      "subject_id" => subject.id,
      "organization_id" => subject.organization_id,
      "project_id" => subject.project_id,
      "user_id" => user_id,
      "run_type" => to_string(run_type),
      "trigger_message" => message,
      "input" => input,
      "run_id" => opts[:run_id]
    }

    args
    |> KickoffWorker.new()
    |> Oban.insert()
    |> normalize_insert_result()
  end

  defp normalize_message(message, opts) when is_binary(message) do
    case String.trim(message) do
      "" ->
        {:error, :empty_message}

      trimmed ->
        max = opts[:max_message_chars] || @max_message_chars
        if byte_size(trimmed) > max, do: {:error, :message_too_long}, else: {:ok, trimmed}
    end
  end

  defp normalize_message(_message, _opts), do: {:error, :invalid_message}

  defp scope_user_id(%{user: %{id: id}}) when not is_nil(id), do: {:ok, id}
  defp scope_user_id(%{user_id: id}) when not is_nil(id), do: {:ok, id}
  defp scope_user_id(_scope), do: {:error, :unauthorized}

  defp normalize_insert_result({:ok, %Oban.Job{conflict?: true}}), do: {:error, :agent_busy}
  defp normalize_insert_result(other), do: other
end
