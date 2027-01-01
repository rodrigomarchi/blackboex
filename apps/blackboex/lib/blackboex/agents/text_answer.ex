defmodule Blackboex.Agents.TextAnswer do
  @moduledoc """
  What the model answers to work on one text: a page, or the code of a playground.

  - A block with the whole text, when it is new or changes almost whole
  - SEARCH/REPLACE edits, when a part of it changes: the rest stays exactly as it was
  - `Answer:` and a text for the person, when nothing has to change
  """

  alias Blackboex.LLM.Edits
  alias Blackboex.LLM.PromptSanitizer

  @answer ~r/\A\s*Answer:[ \t]*(.+)/s
  @summary ~r/^[ \t]*Summary:[ \t]*(.+)$/m
  @end_of_text ~r/^(?:`{3,}|~{3,}|>{7} REPLACE)[ \t]*$/m

  @type extract :: (String.t() -> {:ok, String.t()} | {:error, :no_block | :open_block})
  @type t ::
          {:ok, text :: String.t(), summary :: String.t() | nil}
          | {:answer, String.t()}
          | {:unchanged, summary :: String.t() | nil}
          | {:error, problem :: String.t()}

  @doc "The format, for the prompt. `fence` is what opens the block, such as three tildes and `markdown`."
  @spec format(String.t(), String.t()) :: String.t()
  def format(name, fence) do
    """
    ## How to answer
    Answer in ONE of these three ways, with no text before it.

    1. To write the #{name} for the first time, or when almost all of it changes: one block with ALL of it.
    What is not in the block is deleted, so a block never has only the part that changes.

    #{fence}
    the whole #{name}
    #{String.replace(fence, ~r/\w+$/, "")}

    2. To change a part of the #{name}: one or more edits. SEARCH is an exact copy of whole lines of the #{name} as
    it is now, with enough of them to be in only one place. An empty REPLACE deletes them. What is not in
    an edit stays as it is, so never write it again:

    <<<<<<< SEARCH
    the lines of now
    =======
    the new lines
    >>>>>>> REPLACE

    After the block or the edits, add one line that begins with "Summary:" and says to the person, in one or two
    sentences and in the language of the request, what changed.

    3. When the person asks something, or asks for what cannot be done here, change nothing. Begin with "Answer:"
    and write the answer for the person in markdown, in the language of the request. Never say that something
    changed: with this way nothing does.
    """
  end

  @doc "What an answer does to the `current` text. `extract` finds the block with a whole one."
  @spec read(String.t(), String.t(), extract()) :: t()
  def read(answer, current, extract) do
    answer = answer |> String.replace("\r\n", "\n") |> PromptSanitizer.restore()

    case Regex.run(@answer, answer) do
      [_all, text] -> {:answer, String.trim(text)}
      nil -> answer |> text(current, extract) |> compare(current, summary(answer))
    end
  end

  @doc "The same for `Agents.SingleCall`. `build` makes the result of a new text."
  @spec check(t(), (String.t(), String.t() | nil -> result)) ::
          result | {:ok, map()} | {:error, String.t()} | {:error, String.t(), map()}
        when result: {:ok, map()} | {:error, String.t()}
  def check(read, build) do
    case read do
      {:ok, text, summary} ->
        build.(text, summary)

      {:answer, text} ->
        {:ok, %{kind: :explain, summary: text}}

      {:unchanged, _summary} ->
        {:error,
         "With this answer nothing changes. Make the change, or begin with \"Answer:\" and say why there is none.",
         %{kind: :explain, summary: "Nothing changed: the AI gave back the same text."}}

      {:error, problem} ->
        {:error, problem}
    end
  end

  @doc "How the chat shows each way while it arrives. Edits are not shown."
  @spec stream_config(atom(), Regex.t()) :: Blackboex.Agents.FenceStream.config()
  def stream_config(kind, open) do
    %{
      kind: kind,
      open: open,
      hidden: ~r/\A\s*<<<<<<< SEARCH/,
      prose: %{kind: :explain, after_bytes: 8, prefix: ~r/\A\s*Answer:\s*/, required: true}
    }
  end

  defp text(answer, current, extract) do
    case {Edits.read(answer), answer =~ ~r/^<<<<<<< SEARCH/m} do
      {[], true} -> {:error, "An edit does not end. Its last line must be `>>>>>>> REPLACE`."}
      {[], false} -> whole(extract.(answer))
      {edits, _marked} -> change(edits, current)
    end
  end

  defp change(edits, current) do
    case Edits.apply(current, edits) do
      # An edit that deletes the first lines leaves their break
      {:ok, text} -> {:ok, String.trim_leading(text, "\n")}
      {:error, problem} -> {:error, "Nothing changed. #{problem}"}
    end
  end

  defp whole({:ok, ""}), do: {:error, "The block is empty."}
  defp whole({:ok, text}), do: {:ok, text}

  defp whole({:error, :open_block}),
    do: {:error, "The block does not end. Its last line must be only the fence."}

  defp whole({:error, :no_block}) do
    {:error,
     "There is no block with the whole text, no edit, and no text that begins with \"Answer:\"."}
  end

  defp compare({:ok, text}, current, summary) do
    if String.trim(text) == String.trim(current),
      do: {:unchanged, summary},
      else: {:ok, text, summary}
  end

  defp compare(error, _current, _summary), do: error

  # The text can have a line like this one too, so only what comes after it counts
  defp summary(answer) do
    with [_ | _] = ends <- Regex.scan(@end_of_text, answer, return: :index),
         [{start, length}] <- List.last(ends),
         rest = binary_part(answer, start + length, byte_size(answer) - start - length),
         [_all, summary] <- Regex.run(@summary, rest) do
      String.trim(summary)
    else
      _none -> nil
    end
  end
end
