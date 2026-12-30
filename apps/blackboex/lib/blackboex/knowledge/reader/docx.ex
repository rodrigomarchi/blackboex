defmodule Blackboex.Knowledge.Reader.Docx do
  @moduledoc "The text of a Word document: a ZIP file with the text in `word/document.xml`."

  alias Blackboex.Knowledge.Reader.Xml
  alias Blackboex.Knowledge.Reader.Zip
  alias Blackboex.Knowledge.Splitter

  @document "word/document.xml"

  @spec read(binary()) :: {:ok, [Splitter.part()]} | {:error, String.t()}
  def read(data) do
    case Zip.read(data, @document) do
      {:ok, xml} -> {:ok, [{nil, xml |> Xml.marks() |> text()}]}
      :error -> {:error, "It is not a Word document that can be read."}
    end
  end

  defp text(marks) do
    {done, _state} = Enum.map_reduce(marks, %{text?: false}, &mark/2)
    IO.iodata_to_binary(done)
  end

  # Only what is inside `w:t` is a text of the person
  defp mark({:open, "w:t", _attributes}, state), do: {"", %{state | text?: true}}
  defp mark({:close, "w:t"}, state), do: {"", %{state | text?: false}}
  defp mark({:text, text}, %{text?: true} = state), do: {text, state}
  defp mark({:open, "w:pstyle", attributes}, state), do: {title(attributes), state}
  defp mark({:open, name, _attributes}, state) when name in ~w(w:br w:cr), do: {"\n", state}
  defp mark({:open, "w:tab", _attributes}, state), do: {" ", state}
  defp mark({:close, "w:tc"}, state), do: {" | ", state}
  defp mark({:close, name}, state) when name in ~w(w:p w:tr), do: {"\n\n", state}
  defp mark(_other, state), do: {"", state}

  defp title(attributes) do
    case Regex.run(
           ~r/w:val="(?:Heading|heading |Title|Ttulo|berschrift|Titre)([1-6]?)"/,
           attributes
         ) do
      [_all, ""] -> "# "
      [_all, level] -> String.duplicate("#", String.to_integer(level)) <> " "
      nil -> ""
    end
  end
end
