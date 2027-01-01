defmodule Blackboex.Agents.SingleCall do
  @moduledoc """
  The call to the model of the flow, page and playground agents.

  The answer goes to a check of the agent. When the check refuses it, the model hears why and
  answers again, at most twice.
  """

  require Logger

  alias Blackboex.Agents.StreamManager
  alias Blackboex.LLM
  alias Blackboex.LLM.PromptFragments
  alias Blackboex.LLM.PromptSanitizer
  alias ReqLLM.Context

  @corrections 2
  @max_problem_chars 5_000

  @llm_opts [
    :api_key,
    :base_url,
    :client,
    :model,
    :on_usage,
    :organization_id,
    :project_id,
    :provider,
    :provider_options,
    :token_callback,
    :user_id
  ]

  @type opts :: [
          run_id: String.t() | nil,
          token_callback: (String.t() -> :ok) | nil,
          on_usage: (map() -> term()) | nil,
          client: module() | nil,
          history: [%{role: String.t(), content: String.t()}] | nil,
          project_id: Ecto.UUID.t() | nil,
          organization_id: Ecto.UUID.t() | nil,
          user_id: integer() | String.t() | nil,
          api_key: String.t() | nil
        ]

  @typedoc """
  Reads the answer. The problem is a sentence for the model and for the person. With a result, the
  answer is still good to show when the model cannot correct it.
  """
  @type check ::
          (String.t() -> {:ok, map()} | {:error, String.t()} | {:error, String.t(), map()})

  @doc """
  Calls the model with a text, or with a conversation to continue. `operation` identifies the agent in
  the usage records.
  """
  @spec run(String.t(), String.t(), String.t() | [ReqLLM.Message.t()], opts(), check()) ::
          {:ok, map()} | {:error, String.t()}
  def run(operation, system, prompt, opts, check) do
    llm_opts =
      opts |> Keyword.take(@llm_opts) |> Keyword.merge(system: system, operation: operation)

    ask(prompt, llm_opts, opts, check, @corrections)
  end

  defp ask(prompt, llm_opts, opts, check, corrections) do
    case LLM.stream_text(prompt, llm_opts) do
      {:ok, answer} ->
        on_screen(opts[:run_id], &StreamManager.flush_remaining/1)

        with {:correct, problem} <- read(check.(answer.content), corrections) do
          Logger.info("#{llm_opts[:operation]} asks for a correction: #{problem}")
          on_screen(opts[:run_id], &StreamManager.reset/1)
          ask(correction(prompt, answer, problem), llm_opts, opts, check, corrections - 1)
        end

      {:error, reason} ->
        {:error, LLM.error_message(reason)}
    end
  end

  defp on_screen(nil, _change), do: :ok
  defp on_screen(run_id, change), do: change.(run_id)

  defp read({:ok, result}, _corrections), do: {:ok, result}
  defp read({:error, _problem, result}, 0), do: {:ok, result}

  defp read({:error, problem}, 0),
    do: {:error, "The AI did not give a good answer, and could not correct it: #{problem}"}

  defp read(error, _corrections), do: {:correct, elem(error, 1)}

  defp correction(prompt, answer, problem) when is_binary(prompt),
    do: correction([Context.user(prompt)], answer, problem)

  defp correction(messages, answer, problem) do
    problem =
      problem
      |> PromptSanitizer.sanitize(max_chars: @max_problem_chars)
      |> PromptFragments.untrusted_data_wrapper("problem")

    request = """
    Your answer cannot be used:
    #{problem}
    Answer again, complete and in the format of the system message. Correct only this problem.
    Nobody saw that answer: in the text for the person, say what the result does for their request,
    and nothing about this problem or its correction.
    """

    # A provider refuses a message without text
    said = if String.trim(answer.content) == "", do: [], else: [answer.message]
    messages ++ said ++ [Context.user(request)]
  end
end
