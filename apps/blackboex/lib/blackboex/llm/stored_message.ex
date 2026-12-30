defmodule Blackboex.LLM.StoredMessage do
  @moduledoc """
  Ecto type that keeps a message of a model exactly as the provider returned it.

  A conversation that continues later must send back details that only the provider
  understands, such as signatures. JSON would lose their shape.
  """

  use Ecto.Type

  alias ReqLLM.Message

  @impl true
  @spec type() :: :binary
  def type, do: :binary

  @impl true
  @spec cast(term()) :: {:ok, Message.t()} | :error
  def cast(%Message{} = message), do: {:ok, message}
  def cast(_other), do: :error

  @impl true
  @spec load(binary()) :: {:ok, Message.t()} | :error
  def load(binary) do
    # Only atoms that exist are read, and they come from these modules. A release has them all
    # in memory, but in development each one loads when it is used
    Code.ensure_all_loaded(Application.spec(:req_llm, :modules))

    with %Message{} = message <- Plug.Crypto.non_executable_binary_to_term(binary, [:safe]),
         do: {:ok, message},
         else: (_other -> :error)
  end

  @impl true
  @spec dump(term()) :: {:ok, binary()} | :error
  def dump(%Message{} = message), do: {:ok, :erlang.term_to_binary(message, [:compressed])}
  def dump(_other), do: :error
end
