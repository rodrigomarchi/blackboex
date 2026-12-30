defmodule Blackboex.Agents.SingleCall do
  @moduledoc """
  The one LLM call of the flow, page and playground agents. It streams when there is a token
  callback, and tries again without streaming when the stream breaks.
  """

  require Logger

  alias Blackboex.Agents.StreamManager
  alias Blackboex.LLM
  alias Blackboex.LLM.SpendingLimitError
  alias Blackboex.LogSanitizer

  @llm_opts [
    :api_key,
    :base_url,
    :client,
    :model,
    :organization_id,
    :project_id,
    :provider,
    :provider_options,
    :user_id
  ]

  @type usage :: %{
          input_tokens: non_neg_integer(),
          output_tokens: non_neg_integer(),
          cost_micros: non_neg_integer()
        }

  @type opts :: [
          run_id: String.t() | nil,
          token_callback: (String.t() -> :ok) | nil,
          client: module() | nil,
          history: [%{role: String.t(), content: String.t()}] | nil,
          project_id: Ecto.UUID.t() | nil,
          organization_id: Ecto.UUID.t() | nil,
          user_id: integer() | String.t() | nil,
          api_key: String.t() | nil
        ]

  @doc "Calls the model. `operation` identifies the agent in the usage records."
  @spec run(String.t(), String.t(), String.t(), opts()) ::
          {:ok, String.t(), usage()} | {:error, term()}
  def run(operation, system, prompt, opts) do
    llm_opts =
      opts |> Keyword.take(@llm_opts) |> Keyword.merge(system: system, operation: operation)

    with {:ok, result} <- call(prompt, llm_opts, opts[:token_callback]) do
      if run_id = opts[:run_id], do: StreamManager.flush_remaining(run_id)

      usage =
        Map.new([:input_tokens, :output_tokens, :cost_micros], &{&1, Map.get(result, &1) || 0})

      {:ok, result.content, usage}
    end
  end

  @doc "What a person can read about a failure. The details go to the log."
  @spec public_error(String.t(), term()) :: :not_configured | String.t()
  def public_error(_operation, :not_configured), do: :not_configured
  def public_error(_operation, %SpendingLimitError{message: message}), do: message
  def public_error(_operation, reason) when is_binary(reason), do: reason

  def public_error(operation, reason) do
    Logger.warning("#{operation} LLM failure: #{LogSanitizer.sanitize(reason)}")
    "LLM request failed. Please try again."
  end

  defp call(prompt, llm_opts, nil), do: LLM.generate_text(prompt, llm_opts)

  defp call(prompt, llm_opts, token_callback) when is_function(token_callback, 1) do
    LLM.stream_text(prompt, Keyword.put(llm_opts, :token_callback, token_callback))
  rescue
    error ->
      Logger.debug(
        "#{llm_opts[:operation]} stream failed, falling back to sync: #{Exception.message(error)}"
      )

      call(prompt, llm_opts, nil)
  end
end
