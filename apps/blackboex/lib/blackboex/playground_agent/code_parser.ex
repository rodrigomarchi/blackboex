defmodule Blackboex.PlaygroundAgent.CodeParser do
  @moduledoc """
  Extracts the whole code of a playground from an LLM response.

  Expected response shape:

      ```elixir
      # generated code
      ```
  """

  alias Blackboex.CodeGen.UserCode
  alias Blackboex.LLM.Block

  @open [{"`", ["elixir", "ex"]}, {"`", [""]}]

  @spec extract_code(String.t()) :: {:ok, String.t()} | {:error, :no_block | :open_block}
  def extract_code(content) when is_binary(content),
    do: Block.extract(content, open: @open, complete?: &match?({:ok, _ast}, UserCode.parse(&1)))
end
