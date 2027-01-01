defmodule Blackboex.Knowledge.Reader do
  @moduledoc """
  The text of a file: PDF, Word (`.docx`), HTML, and every kind of text. Titles come as in Markdown.

  All of it happens here, without another program or a provider. The error is for people.
  """

  alias Blackboex.Files.ContentType
  alias Blackboex.Knowledge.Reader.Docx
  alias Blackboex.Knowledge.Reader.Pdf
  alias Blackboex.Knowledge.Reader.Xml
  alias Blackboex.Knowledge.Splitter

  @docx "application/vnd.openxmlformats-officedocument.wordprocessingml.document"

  # A small file can become a very large one, so another process reads it, with a limit
  @max_memory 500_000_000
  @timeout_ms 120_000

  @type part :: Splitter.part()

  @doc "Whether there is something to read in a file of this type."
  @spec reads?(String.t()) :: boolean()
  def reads?(type), do: type in ["application/pdf", @docx] or ContentType.text?(type)

  @spec read(String.t(), binary()) :: {:ok, [Splitter.part()]} | {:error, String.t()}
  def read(type, data) do
    with {:ok, parts} <- apart(fn -> parts(type, data) end) do
      parts = for {page, text} <- parts, text = clean(text), text != "", do: {page, text}

      if parts == [],
        do: {:error, "There is no text in it. A scanned page is only an image."},
        else: {:ok, parts}
    end
  end

  defp parts("application/pdf", data), do: Pdf.read(data)
  defp parts(@docx, data), do: Docx.read(data)
  defp parts("text/html", data), do: {:ok, [{nil, data |> text() |> Xml.html_text()}]}

  defp parts(type, data) do
    if ContentType.text?(type),
      do: {:ok, [{nil, text(data)}]},
      else: {:error, "Only PDF, Word (.docx), HTML and text files can be read."}
  end

  defp apart(fun) do
    words = div(@max_memory, :erlang.system_info(:wordsize))
    limit = %{size: words, kill: true, error_logger: false, include_shared_binaries: true}

    {pid, ref} =
      :erlang.spawn_opt(fn -> exit({:done, fun.()}) end, [:monitor, max_heap_size: limit])

    receive do
      {:DOWN, ^ref, :process, ^pid, {:done, result}} ->
        result

      {:DOWN, ^ref, :process, ^pid, :killed} ->
        {:error, "It is too large to read."}

      {:DOWN, ^ref, :process, ^pid, _broken} ->
        {:error, "It is broken, or in a form that we do not know."}
    after
      @timeout_ms ->
        Process.demonitor(ref, [:flush])
        Process.exit(pid, :kill)
        {:error, "It is too large to read."}
    end
  end

  # Old programs still save texts in Latin-1
  defp text(<<0xEF, 0xBB, 0xBF, text::binary>>), do: text(text)

  defp text(data),
    do: if(String.valid?(data), do: data, else: :unicode.characters_to_binary(data, :latin1))

  # PostgreSQL refuses the character zero
  defp clean(text) do
    text
    |> String.replace_invalid("")
    |> String.replace(~r/[\x00-\x08\x0B\x0C\x0E-\x1F\x{AD}]/u, "")
    |> String.normalize(:nfc)
    |> String.trim()
  end
end
