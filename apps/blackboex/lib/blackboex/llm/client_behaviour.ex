defmodule Blackboex.LLM.ClientBehaviour do
  @moduledoc """
  Behaviour of the LLM clients, so tests can replace the real one with a mock.

  Options come from `Blackboex.LLM.Config.client_for_project/1`: `:model`, `:provider`,
  `:base_url` and the credentials. There is no fallback for the whole instance.

  The real client maps `401` to `:invalid_api_key` and `429` to `:rate_limited`.
  """

  @typedoc "One text, or the messages of a conversation."
  @type prompt :: String.t() | [ReqLLM.Message.t()]

  @typedoc "`message` is the answer as the provider sent it, with the calls to tools."
  @type answer :: %{
          required(:content) => String.t(),
          required(:usage) => map(),
          optional(:finish_reason) => atom() | nil,
          optional(:message) => ReqLLM.Message.t()
        }

  @callback generate_text(prompt :: prompt(), opts :: keyword()) ::
              {:ok, answer()} | {:error, term()}

  @typedoc "One list of numbers for each text, in the same order."
  @type embeddings :: %{vectors: [[number()]], usage: map()}

  @callback embed(texts :: [String.t()], opts :: keyword()) ::
              {:ok, embeddings()} | {:error, term()}

  @doc "The pieces of the text, or a whole answer at once."
  @callback stream_text(prompt :: prompt(), opts :: keyword()) ::
              {:ok, Enumerable.t() | answer()} | {:error, term()}
end
