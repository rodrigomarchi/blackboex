defmodule Blackboex.LLM.Failure do
  @moduledoc """
  Why a call to a model did not work.

  ReqLLM gives a different error for each provider, transport and moment of the answer.
  `from/1` is the only place that reads them, and the rest of the code sees one `t:t/0`.
  The details go to the log, and `message/1` is what a person reads.
  """

  alias Blackboex.LLM.SpendingLimitError
  alias Blackboex.LogSanitizer

  @typedoc """
  - `:answer_too_long` - the model stopped at its limit of tokens
  - `:answer_incomplete` - the connection ended before the answer did
  - `:provider_refused` - with the HTTP status and what the provider said about it
  """
  @type t ::
          :invalid_api_key
          | :missing_api_key
          | :no_credit
          | :rate_limited
          | :timeout
          | :provider_unavailable
          | :request_too_long
          | :answer_too_long
          | :answer_incomplete
          | :answer_filtered
          | :call_failed
          | {:provider_refused, pos_integer(), String.t()}

  @known [
    :invalid_api_key,
    :missing_api_key,
    :no_credit,
    :rate_limited,
    :timeout,
    :provider_unavailable,
    :request_too_long,
    :answer_too_long,
    :answer_incomplete,
    :answer_filtered
  ]

  @unavailable [:provider_unavailable, :rate_limited]
  @credit_codes ["insufficient_quota", "insufficient_credits", "billing_hard_limit_reached"]
  @length_codes ["context_length_exceeded", :context_length_exceeded]
  @statuses %{
    401 => :invalid_api_key,
    402 => :no_credit,
    408 => :provider_unavailable,
    413 => :request_too_long,
    429 => :rate_limited
  }
  # Errors can be inside each other, and never this deep
  @deepest 8

  @doc "Translates an error of ReqLLM, of the connection or of a client."
  @spec from(term()) :: t()
  def from(reason), do: find(reason, @deepest) || :call_failed

  defp find(_reason, 0), do: nil
  defp find(reason, _depth) when reason in @known, do: reason
  defp find(%ReqLLM.Error.API.Timeout{}, _depth), do: :timeout
  defp find(%{status: status} = error, _depth) when is_integer(status), do: refused(status, error)
  defp find(%{cause: cause}, depth) when cause != nil, do: find(cause, depth - 1)
  defp find(%{source: %{reason: _} = source}, depth), do: find(source, depth - 1)
  defp find(%{reason: :timeout}, _depth), do: :timeout

  # There was a connection, so the provider can have done the work, and charge it
  defp find(%{reason: reason}, _depth) when reason in [:closed, :econnreset],
    do: :answer_incomplete

  defp find(%Req.TransportError{}, _depth), do: :provider_unavailable
  defp find(%Mint.TransportError{}, _depth), do: :provider_unavailable
  defp find(%Finch.TransportError{}, _depth), do: :provider_unavailable
  defp find(%Finch.Error{}, _depth), do: :provider_unavailable
  defp find(%{reason: reason}, depth) when not is_binary(reason), do: find(reason, depth - 1)

  defp find({wrapper, reason}, depth) when is_atom(wrapper), do: find(reason, depth - 1)
  defp find(_unknown, _depth), do: nil

  defp refused(status, error) do
    code = code(error)

    cond do
      code in @credit_codes -> :no_credit
      code in @length_codes -> :request_too_long
      status >= 500 -> :provider_unavailable
      true -> @statuses[status] || {:provider_refused, status, detail(error)}
    end
  end

  # Without streaming ReqLLM leaves the code in the body
  defp code(%{kind: :context_length_exceeded}), do: :context_length_exceeded
  defp code(%{provider_code: code}) when code != nil, do: code
  defp code(%{response_body: %{"error" => %{} = error}}), do: error["code"] || error["type"]
  defp code(%{response_body: %{} = body}), do: body["code"] || body["type"]
  defp code(_error), do: nil

  @doc "What the provider said, without keys, for the log and for who manages the integration."
  @spec detail(term()) :: String.t()
  def detail(%{__exception__: true} = error),
    do: error |> Exception.message() |> LogSanitizer.sanitize()

  def detail(%{reason: reason}) when is_binary(reason), do: LogSanitizer.sanitize(reason)
  def detail(reason), do: LogSanitizer.sanitize(reason)

  @doc """
  Whether to ask again in some seconds. Never after a timeout or a lost connection: the provider can
  charge both calls.
  """
  @spec repeat?(t()) :: boolean()
  def repeat?(failure), do: failure in @unavailable

  @doc "Whether the provider is the one that does not work, and not the request or the key."
  @spec provider?(t()) :: boolean()
  def provider?(failure), do: failure in [:timeout, :answer_incomplete | @unavailable]

  @doc "The seconds that the provider asked to wait."
  @spec retry_after(term()) :: non_neg_integer() | nil
  def retry_after(%{headers: headers}) when headers not in [nil, [], %{}] do
    with {_name, value} <-
           Enum.find(headers, fn {name, _value} -> String.downcase(name) == "retry-after" end),
         {seconds, _rest} when seconds >= 0 <- value |> List.wrap() |> hd() |> Integer.parse() do
      seconds
    else
      _no_seconds -> nil
    end
  end

  def retry_after(%{cause: cause}) when cause != nil, do: retry_after(cause)
  def retry_after(_reason), do: nil

  @doc "The name of a failure in the records of usage."
  @spec name(t()) :: String.t()
  def name({:provider_refused, status, _detail}), do: "provider_refused_#{status}"
  def name(failure), do: Atom.to_string(failure)

  # The request can be the cause of the others
  @no_answer [:not_configured, :llm_circuit_open, :answer_incomplete, :timeout, :no_credit] ++
               [:invalid_api_key | @unavailable]
  @refused "The AI provider refused the request: HTTP"

  @doc """
  Whether an error that a person reads says that the AI did not answer, because of the provider,
  the key or the money. Then what asked it is not wrong, and there is nothing to repair in it.
  """
  @spec no_answer?(String.t() | nil) :: boolean()
  def no_answer?(nil), do: false

  def no_answer?(error) do
    texts = [SpendingLimitError.reached(), @refused | Enum.map(@no_answer, &message/1)]
    String.contains?(error, texts)
  end

  @doc "What a person reads. It also takes what stops a call before it starts."
  @spec message(t() | SpendingLimitError.t() | :not_configured | :llm_circuit_open | term()) ::
          String.t()
  def message(%SpendingLimitError{message: message}), do: message
  def message(:not_configured), do: "This project has no active AI integration"

  def message(failure) when failure in [:invalid_api_key, :missing_api_key],
    do: "The AI provider refused the key of the integration"

  def message(:no_credit), do: "The account of the AI provider has no credit"

  def message(:rate_limited),
    do: "The AI provider is not available: too many requests. Try again in a minute"

  def message(:timeout), do: "The AI provider took too long to answer"

  def message(:provider_unavailable),
    do: "The AI provider is not available. Try again in a minute"

  def message(:llm_circuit_open),
    do:
      "The AI provider is not available: too many failures in the last calls. Try again in a minute"

  def message(:request_too_long), do: "The request is too long for the model of the integration"

  def message(:answer_too_long),
    do: "The answer of the AI is longer than the limit of tokens of the integration"

  def message(:answer_incomplete),
    do: "The connection with the AI provider ended before the answer did. Try again"

  def message(:answer_filtered), do: "The AI provider refused to answer"

  def message({:provider_refused, status, _detail}),
    do: "#{@refused} #{status}. Test the integration to see why"

  def message(_failure), do: "The request to the AI did not work. Try again"
end
