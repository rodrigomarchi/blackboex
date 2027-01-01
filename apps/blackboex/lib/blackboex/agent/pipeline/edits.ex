defmodule Blackboex.Agent.Pipeline.Edits do
  @moduledoc """
  Applies the edits that the model writes to fix files: SEARCH/REPLACE blocks after the path of the
  file (`PromptFragments.search_replace_format/0`).

  An edit that cannot be applied changes nothing and comes back as a problem, for the model to know
  that its try did not happen.
  """

  alias Blackboex.CodeGen.DiffEngine
  alias Blackboex.LLM.PromptSanitizer

  @path ~r/<<<<\s+(\/\S+\.ex)[ \t]*\n/
  @edit ~r/<<<<<<< SEARCH\n(.*?)=======\n(.*?)>>>>>>> REPLACE/s

  @type file :: %{required(:path) => String.t(), required(:content) => String.t()}

  @doc "The files after the edits, and a sentence for each edit that was not applied."
  @spec apply([file()], String.t()) :: {[file()], [String.t()]}
  def apply(files, answer) do
    case parse(answer) do
      [] -> {files, ["The answer had no edits in the format that was asked."]}
      edits -> Enum.reduce(edits, {files, []}, &apply_edit/2)
    end
  end

  defp parse(answer) do
    answer = answer |> String.replace("\r\n", "\n") |> PromptSanitizer.restore()

    # The text before the first path belongs to no file
    [_before | parts] = Regex.split(@path, answer, include_captures: true)

    for [marker, blocks] <- Enum.chunk_every(parts, 2),
        [_all, path] = Regex.run(@path, marker),
        [_all, search, replace] <- Regex.scan(@edit, blocks) do
      %{path: path, search: without_break(search), replace: without_break(replace)}
    end
  end

  defp without_break(text), do: String.trim_trailing(text, "\n")

  defp apply_edit(%{path: path} = edit, {files, problems}) do
    with %{content: content} <- Enum.find(files, {:error, :no_file}, &(&1.path == path)),
         {:ok, content} <- DiffEngine.apply_search_replace(content, [Map.delete(edit, :path)]) do
      files = Enum.map(files, &if(&1.path == path, do: %{&1 | content: content}, else: &1))
      {files, problems}
    else
      {:error, :no_file} ->
        {files, problems ++ ["There is no file #{path}."]}

      {:error, :search_not_found, search} ->
        {files,
         problems ++ ["This edit of #{path} was not applied, its SEARCH is not in it:\n#{search}"]}
    end
  end
end
