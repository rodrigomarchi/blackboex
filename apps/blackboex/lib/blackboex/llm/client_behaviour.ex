defmodule Blackboex.LLM.ClientBehaviour do
  @moduledoc """
  Behaviour of the LLM clients, so tests can replace the real one with a mock.

  Options come from `Blackboex.LLM.Config.client_for_project/1`: `:model`, `:provider`,
  `:base_url` and the credentials. There is no fallback for the whole instance.

  The real client maps `401` to `:invalid_api_key` and `429` to `:rate_limited`.
  """

  @callback generate_text(prompt :: String.t(), opts :: keyword()) ::
              {:ok, %{content: String.t(), usage: map()}} | {:error, term()}

  @callback stream_text(prompt :: String.t(), opts :: keyword()) ::
              {:ok, Enumerable.t()} | {:error, term()}
end
