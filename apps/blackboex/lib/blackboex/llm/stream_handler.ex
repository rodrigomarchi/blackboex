defmodule Blackboex.LLM.StreamHandler do
  @moduledoc """
  Handles streaming LLM responses by spawning a Task that sends
  token events to a caller process (typically a LiveView).

  Events:
  - `{:llm_token, token}` — each streamed token
  - `{:llm_done, full_response}` — complete accumulated response
  - `{:llm_error, reason}` — error during streaming

  Callers should include `api_key:` in `opts` (per-project Anthropic key).
  If omitted, the production `ReqLLMClient` falls back to the Application
  env and — when that's empty — emits `{:llm_error, :missing_api_key}`.
  """

  alias Blackboex.LLM

  @spec start(pid(), String.t(), keyword()) :: {:ok, pid()}
  def start(caller, prompt, opts) do
    Task.start(fn -> run_stream(caller, prompt, opts) end)
  end

  defp run_stream(caller, prompt, opts) do
    callback = fn token -> send(caller, {:llm_token, token}) end

    opts =
      opts
      |> Keyword.put(:token_callback, callback)
      |> Keyword.put_new(:operation, "stream_handler")

    case LLM.stream_text(prompt, opts) do
      {:ok, %{content: full_response}} ->
        send(caller, {:llm_done, full_response})

      {:error, reason} ->
        send(caller, {:llm_error, reason})
    end
  end
end
