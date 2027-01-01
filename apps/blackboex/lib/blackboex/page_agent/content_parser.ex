defmodule Blackboex.PageAgent.ContentParser do
  @moduledoc """
  Extracts markdown content and an optional summary from an LLM response.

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

      Summary: brief optional description.
  """

  alias Blackboex.LLM.Block

  @summary_max 200
  @default_summary "Content updated by the agent"

  @summary_line ~r/^\s*Summary:\s*(.+)$/m

  @open [{"~", ["markdown", "md", ""]}, {"`", ["markdown", "md"]}]

  @spec extract_content(String.t()) :: {:ok, String.t()} | {:error, :no_block | :open_block}
  def extract_content(content) when is_binary(content), do: Block.extract(content, open: @open)

  @spec extract_summary(String.t()) :: String.t()
  def extract_summary(content) when is_binary(content) do
    case Regex.run(@summary_line, content) do
      [_, summary] -> summary |> String.trim() |> truncate()
      nil -> @default_summary
    end
  end

  defp truncate(text) do
    if String.length(text) > @summary_max do
      String.slice(text, 0, @summary_max) <> "..."
    else
      text
    end
  end
end
