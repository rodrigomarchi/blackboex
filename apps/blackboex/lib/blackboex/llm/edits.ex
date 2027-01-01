defmodule Blackboex.LLM.Edits do
  @moduledoc """
  The SEARCH/REPLACE edits that the model answers with, to change a part of a text and not write it
  all again. An edit that does not fit changes nothing, and the problem goes back to the model.
  """

  alias Blackboex.CodeGen.DiffEngine

  @edit ~r/<<<<<<< SEARCH\n(.*?)=======\n(.*?)>>>>>>> REPLACE/s

  @type edit :: %{search: String.t(), replace: String.t()}

  @doc "The edits of an answer, in order."
  @spec read(String.t()) :: [edit()]
  def read(answer) do
    for [search, replace] <- Regex.scan(@edit, answer, capture: :all_but_first),
        do: %{search: without_break(search), replace: without_break(replace)}
  end

  @doc "The text after all the edits. The problem is a sentence for the model."
  @spec apply(String.t(), [edit()]) :: {:ok, String.t()} | {:error, String.t()}
  def apply(text, edits) do
    case DiffEngine.apply_search_replace(text, edits) do
      {:ok, text} ->
        {:ok, text}

      {:error, :search_not_found, search} ->
        {:error, "This SEARCH is not in it:\n#{search}"}

      {:error, :search_not_unique, search} ->
        {:error,
         "This SEARCH is in more than one place, so it needs more of the lines around it:\n#{search}"}
    end
  end

  defp without_break(text), do: String.trim_trailing(text, "\n")
end
