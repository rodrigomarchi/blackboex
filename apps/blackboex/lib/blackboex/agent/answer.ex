defmodule Blackboex.Agent.Answer do
  @moduledoc """
  What the model writes to build an API: plain text, in parts that begin with `<<<<`.

  - `<<<< /src/prices.ex` and a block of code is a whole file
  - `<<<< /src/prices.ex` and SEARCH/REPLACE blocks change a part of it
  - `<<<< DISPUTE name` and a reason say that an example does not agree with the request

  What cannot be applied changes nothing and comes back as a problem, for the model to know it.
  """

  alias Blackboex.CodeGen.DiffEngine
  alias Blackboex.LLM.Block
  alias Blackboex.LLM.PromptSanitizer

  @header ~r/^<<<<[ \t]+(\/\S+|DISPUTE[ \t].+?)[ \t]*$/m
  @edit ~r/<<<<<<< SEARCH\n(.*?)=======\n(.*?)>>>>>>> REPLACE/s
  @new_file ~r"^/src/([a-z][a-z0-9_]*/)*[a-z][a-z0-9_]*\.ex$"
  @handler "/src/handler.ex"

  @type file :: %{path: String.t(), content: String.t(), file_type: String.t()}
  @type t :: %{
          files: [file()],
          problems: [String.t()],
          disputes: [{name :: String.t(), reason :: String.t()}]
        }

  @doc "The format, for the prompt."
  @spec format() :: String.t()
  def format do
    """
    ## How to answer
    Write only the files that are new or change. Each one begins with its path. A new file, or one that
    changes almost whole, is a block of code with all of it:

    <<<< /src/prices.ex
    ```elixir
    defmodule Prices do
      ...
    end
    ```

    To change a part of a file, write one or more edits. SEARCH is an exact copy of whole lines of the file as
    it is now, with enough of them to be in only one place. An empty REPLACE deletes them:

    <<<< /src/handler.ex
    <<<<<<< SEARCH
    the lines of now
    =======
    the new lines
    >>>>>>> REPLACE
    """
  end

  @doc "The files after the answer. Only the ones in `files`, and new ones in `/src`, can be written."
  @spec apply([file()], String.t()) :: t()
  def apply(files, text) do
    text = text |> String.replace("\r\n", "\n") |> PromptSanitizer.restore()

    case Regex.split(@header, text, include_captures: true) do
      [_no_part] ->
        %{files: files, problems: ["The answer has no files in the format."], disputes: []}

      [_before | parts] ->
        parts
        |> Enum.chunk_every(2)
        |> Enum.reduce(%{files: files, problems: [], disputes: []}, &part/2)
    end
  end

  defp part([header, body], answer) do
    [_all, title] = Regex.run(@header, header)

    case title do
      "/" <> _path -> write(answer, title, body)
      "DISPUTE" <> name -> dispute(answer, String.trim(name), String.trim(body))
    end
  end

  defp dispute(answer, name, reason),
    do: %{answer | disputes: answer.disputes ++ [{name, reason}]}

  defp write(answer, path, body) do
    current = Enum.find(answer.files, &(&1.path == path))

    result =
      case Regex.scan(@edit, body, capture: :all_but_first) do
        [] -> whole(path, current, body)
        edits -> edit(path, current, edits)
      end

    case result do
      {:ok, content} -> %{answer | files: put(answer.files, current, path, content)}
      {:error, problem} -> %{answer | problems: answer.problems ++ [problem]}
    end
  end

  defp whole(path, current, body) do
    if current || path =~ @new_file do
      case Block.code(body) do
        {:ok, code} when code != "" -> {:ok, code <> "\n"}
        {:error, :open_block} -> {:error, "The block of code of #{path} does not end."}
        _nothing -> {:error, "#{path} has no code after it."}
      end
    else
      {:error, "#{path} cannot be written. A new file is in /src, such as /src/prices.ex."}
    end
  end

  defp edit(path, nil, _edits), do: {:error, "There is no file #{path} to change."}

  defp edit(path, current, edits) do
    edits =
      for [search, replace] <- edits,
          do: %{search: without_break(search), replace: without_break(replace)}

    with {:error, :search_not_found, search} <-
           DiffEngine.apply_search_replace(current.content, edits),
         do: {:error, "#{path} did not change. This SEARCH is not in it:\n#{search}"}
  end

  defp without_break(text), do: String.trim_trailing(text, "\n")

  defp put(files, nil, path, content) do
    file = %{path: path, content: content, file_type: "source"}
    if path == @handler, do: [file | files], else: files ++ [file]
  end

  defp put(files, current, _path, content),
    do: Enum.map(files, &if(&1 == current, do: %{&1 | content: content}, else: &1))

  # ── While it arrives ───────────────────────────────────────────

  @doc """
  Two functions, for each piece of the text and for its end. `event` gets when a file starts and ends,
  and `show` its code, line by line. Edits are not shown.
  """
  @spec stream((term() -> term()), (String.t() -> term())) ::
          {(String.t() -> :ok), (-> :ok)}
  def stream(event, show) do
    key = {__MODULE__, make_ref()}
    Process.put(key, {"", nil})

    push = fn text ->
      {rest, state} = Process.get(key)
      {lines, [rest]} = (rest <> text) |> String.split("\n") |> Enum.split(-1)
      Process.put(key, {rest, Enum.reduce(lines, state, &line(&1, &2, event, show))})
      :ok
    end

    finish = fn ->
      {rest, state} = Process.delete(key)
      rest |> line(state, event, show) |> close(event)
    end

    {push, finish}
  end

  # The state is nothing, the path of a file whose code did not start, or its path, its fence and the
  # lines that wait: a fence can be the end of the code, or a part of its documentation
  defp line(line, state, event, show) do
    case {Regex.run(@header, line), state} do
      {[_all, "/" <> _ = path], _state} ->
        close(state, event)
        path

      {[_all, _dispute], _state} ->
        close(state, event)
        nil

      {nil, path} when is_binary(path) ->
        open(line, path, event)

      {nil, {path, fence, waiting}} ->
        code(line, path, fence, waiting, show)

      {nil, nil} ->
        nil
    end
  end

  defp code(fence, path, fence, waiting, show) do
    Enum.each(waiting, &show.(&1 <> "\n"))
    {path, fence, [fence]}
  end

  defp code(line, path, fence, [], show) do
    show.(line <> "\n")
    {path, fence, []}
  end

  defp code(line, path, fence, waiting, _show), do: {path, fence, waiting ++ [line]}

  defp open(line, path, event) do
    case Regex.run(~r/^(`{3,}|~{3,})/, line) do
      [_all, fence] ->
        event.({:file_started, %{path: path}})
        {path, fence, []}

      nil ->
        if line =~ "<<<<<<< SEARCH", do: nil, else: path
    end
  end

  defp close({path, _fence, _waiting}, event) do
    event.({:file_completed, %{path: path}})
    :ok
  end

  defp close(_no_code, _event), do: :ok
end
