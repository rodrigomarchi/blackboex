defmodule Blackboex.PageAgent.ContentParser do
  @moduledoc """
  Extracts the whole markdown content of a page from an LLM response.

  Uses tilde fences (`~~~markdown` / `~~~md` / `~~~`) by default so that
  nested backtick code blocks (```` ```elixir ````) inside the page content
  are preserved. A `~~~markdown` opener is non-ambiguous and CommonMark-
  compliant for nesting. A backtick fence `~~~markdown` fallback covers LLMs
  that default to backticks anyway.

  Expected shape:

      ~~~markdown
      # page content
      ```elixir
      inner code block
      ```
      ~~~
  """

  alias Blackboex.LLM.Block

  @open [{"~", ["markdown", "md", ""]}, {"`", ["markdown", "md"]}]

  @spec extract_content(String.t()) :: {:ok, String.t()} | {:error, :no_block | :open_block}
  def extract_content(content) when is_binary(content), do: Block.extract(content, open: @open)
end
