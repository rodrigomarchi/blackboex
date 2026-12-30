defmodule Blackboex.Knowledge.Prompt do
  @moduledoc "The collections of documents of a project, as the agents read them."

  alias Blackboex.Knowledge.Collection
  alias Blackboex.LLM.PromptSanitizer

  @doc "The collections, or an empty text when there is none."
  @spec describe([Collection.t()]) :: String.t()
  def describe([]), do: ""

  def describe(collections) do
    """
    Collections of documents of the project:
    #{Enum.map_join(collections, "\n", &collection/1)}

    """
  end

  defp collection(collection) do
    [
      "- #{PromptSanitizer.sanitize(collection.name)} (id #{collection.id})",
      PromptSanitizer.sanitize(collection.description || "")
    ]
    |> Enum.reject(&(&1 == ""))
    |> Enum.join(": ")
  end
end
