defmodule Blackboex.FailingLLMClient do
  @moduledoc "An LLM client whose provider never answers."

  @behaviour Blackboex.LLM.ClientBehaviour

  @impl true
  def generate_text(_prompt, _opts), do: {:error, :timeout}

  @impl true
  def embed(_texts, _opts), do: {:error, :timeout}

  @impl true
  def stream_text(_prompt, _opts), do: {:error, :timeout}
end
