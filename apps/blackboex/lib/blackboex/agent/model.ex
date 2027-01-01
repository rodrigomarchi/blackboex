defmodule Blackboex.Agent.Model do
  @moduledoc """
  The calls to the model of a run that builds an API. Each one continues a conversation, and only the
  text goes back in it: what the model thought costs tokens, and no provider needs it without tools.
  """

  alias Blackboex.Agent.Prompts
  alias Blackboex.LLM
  alias ReqLLM.Context

  # How many times the model hears that its answer cannot be read
  @corrections 2

  @typedoc "The options of every call of the run, such as the client and who pays."
  @type options :: keyword()
  @type messages :: [ReqLLM.Message.t()]

  @doc "The answer, and the conversation with it. The error is a sentence for the person."
  @spec ask(options(), String.t(), messages(), (String.t() -> term()) | nil) ::
          {:ok, String.t(), messages()} | {:error, String.t()}
  def ask(options, system, messages, show \\ nil) do
    case LLM.stream_text(messages, options ++ [system: system, token_callback: show]) do
      {:ok, %{content: text}} ->
        # Some providers refuse an empty message
        said = if String.trim(text) == "", do: "(nothing)", else: text
        {:ok, text, messages ++ [Context.assistant(said)]}

      {:error, reason} ->
        {:error, LLM.error_message(reason)}
    end
  end

  @doc "Asks until `read` accepts the answer, and gives what it read."
  @spec ask_data(options(), String.t(), String.t(), (String.t() -> tuple())) :: tuple()
  def ask_data(options, system, prompt, read),
    do: ask_data(options, system, [Context.user(prompt)], read, @corrections)

  defp ask_data(options, system, messages, read, corrections) do
    with {:ok, text, messages} <- ask(options, system, messages),
         {:error, problem} <- read.(text) do
      if corrections > 0 do
        again = "#{Prompts.feedback([], problem)}Answer again, whole."
        ask_data(options, system, messages ++ [Context.user(again)], read, corrections - 1)
      else
        {:error, "The AI did not give a good answer, and could not correct it: #{problem}"}
      end
    end
  end
end
