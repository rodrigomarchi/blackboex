defmodule Blackboex.LLM.Block do
  @moduledoc """
  The fenced block that the model answers with: a page, a flow or a file of code.

  What is inside can have its own fences, as a page with examples or the documentation of a
  function. So a block does not always end at the first fence, and `extract/2` decides where.
  """

  alias Blackboex.CodeGen.UserCode
  alias Blackboex.LLM.PromptSanitizer

  @fence ~r/(`{3,}|~{3,})[ \t]*([\w+#.-]*)[ \t]*$/
  @own_line ~r/^[ \t]*(`{3,}|~{3,})[ \t]*([\w+#.-]*)[ \t]*$/

  @typedoc """
  - `:open` - what opens the block, the best first: the character of the fence and its languages
  - `:complete?` - whether a text is whole, such as code that parses. Without it, the block goes as
    far as it can, so that nothing is lost
  """
  @type option ::
          {:open, [{String.t(), [String.t()]}]} | {:complete?, (String.t() -> boolean())}

  @doc "The content of the block. `:open_block` is a block that never ends."
  @spec extract(String.t(), [option()]) :: {:ok, String.t()} | {:error, :no_block | :open_block}
  def extract(answer, options) do
    lines = answer |> String.replace("\r\n", "\n") |> String.split("\n")

    case Enum.find_value(options[:open], &open(lines, &1)) do
      nil ->
        {:error, :no_block}

      {fence, languages, rest} ->
        with {:ok, body} <- choose(ends(rest, fence, languages), rest, options[:complete?]),
             do: {:ok, body |> String.trim() |> PromptSanitizer.restore()}
    end
  end

  @doc "The JSON of an answer, in a block or not. The problem is a sentence for the model."
  @spec json(String.t()) :: {:ok, term()} | {:error, String.t()}
  def json(answer) do
    json =
      case extract(answer, open: [{"`", ["json", ""]}]) do
        {:ok, json} -> json
        {:error, _no_block} -> answer
      end

    with {:error, error} <- Jason.decode(json),
         do: {:error, "This is not valid JSON: #{Exception.message(error)}"}
  end

  @doc "The code of an answer. It ends where it parses, or at the first fence when nothing does."
  @spec code(String.t()) :: {:ok, String.t()} | {:error, :no_block | :open_block}
  def code(answer) do
    extract(answer,
      open: [{"`", ["elixir", "ex", "exs", ""]}, {"~", ["elixir", "ex", "exs", ""]}],
      complete?: &match?({:ok, _ast}, UserCode.parse(&1))
    )
  end

  defp open(lines, {char, languages}) do
    lines
    |> Enum.with_index()
    |> Enum.find_value(fn {line, index} ->
      with [_, fence, language] <- Regex.run(@fence, line),
           true <- String.starts_with?(fence, char) and language in languages do
        {fence, languages, Enum.drop(lines, index + 1)}
      else
        _other -> nil
      end
    end)
  end

  # Each place where the block can end, until another block of the same kind starts
  defp ends(lines, fence, languages) do
    lines
    |> Enum.with_index()
    |> Enum.reduce_while([], fn {line, index}, found ->
      language = same_fence(line, fence)

      cond do
        language == "" -> {:cont, [index | found]}
        language in languages and found != [] -> {:halt, found}
        true -> {:cont, found}
      end
    end)
    |> Enum.reverse()
  end

  defp same_fence(line, fence) do
    with [_, other, language] <- Regex.run(@own_line, line),
         true <- String.starts_with?(other, fence),
         do: language,
         else: (_other -> nil)
  end

  defp choose([], rest, complete?) do
    body = Enum.join(rest, "\n")
    if complete? && complete?.(body), do: {:ok, body}, else: {:error, :open_block}
  end

  defp choose(ends, rest, nil), do: {:ok, body(rest, List.last(ends))}

  defp choose([first | _] = ends, rest, complete?) do
    bodies = Stream.map(ends, &body(rest, &1))
    {:ok, Enum.find(bodies, body(rest, first), complete?)}
  end

  defp body(lines, index), do: lines |> Enum.take(index) |> Enum.join("\n")
end
