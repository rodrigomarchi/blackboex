defmodule Blackboex.Knowledge.ReaderTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  import Blackboex.FilesFixtures, only: [png: 0]

  alias Blackboex.Knowledge.Reader

  @docx "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
  @samples Path.expand("../../../priv/samples/files", __DIR__)

  defp pdf(objects, trailer \\ "<< /Root 1 0 R >>") do
    body = Enum.map_join(objects, "\n", fn {id, value} -> "#{id} 0 obj\n#{value}\nendobj" end)
    "%PDF-1.4\n#{body}\ntrailer\n#{trailer}\n%%EOF"
  end

  defp one_page(drawing, font \\ "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>") do
    pdf([
      {1, "<< /Type /Catalog /Pages 2 0 R >>"},
      {2, "<< /Type /Pages /Kids [3 0 R] /Resources << /Font << /F1 5 0 R >> >> >>"},
      {3, "<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>"},
      {4, "<< /Length #{byte_size(drawing)} >>\nstream\n#{drawing}\nendstream"},
      {5, font}
    ])
  end

  defp read_pdf(data), do: Reader.read("application/pdf", data)

  describe "PDF" do
    test "of a browser: compressed, with its own letters, titles and pages" do
      data = File.read!(Path.join(@samples, "warranty.pdf"))
      assert {:ok, [{1, first}, {2, second}]} = read_pdf(data)
      assert first =~ ~r/^# Warranty and repairs\n\nEvery desk lamp has a warranty of 24 months/
      assert first =~ "\n\n## How to ask for a repair\n\nWrite to the support team"
      assert second =~ "Switch $12"
    end

    test "the distance between the letters makes the words and the lines" do
      drawing = """
      BT /F1 12 Tf 72 700 Td [(Hel) 20 (lo) -300 (wor) (ld)] TJ
      0 -14 Td (Second line, a bro-) Tj 0 -14 Td (ken word \\(and \\101\\)) Tj
      0 -60 Td <4661722061776179> Tj ET
      """

      assert read_pdf(one_page(drawing)) ==
               {:ok, [{1, "Hello world\nSecond line, a broken word (and A)\n\nFar away"}]}
    end

    test "with the names of its letters" do
      font = """
      << /Type /Font /Subtype /Type1 /FirstChar 1 /Widths [600 600 600 600]
         /Encoding << /Differences [1 /ccedilla /atilde /fi /uni20AC] >> >>
      """

      assert {:ok, [{1, text}]} = read_pdf(one_page("BT /F1 12 Tf <01020304> Tj ET", font))
      assert text == "\u00E7\u00E3fi\u20AC"
    end

    test "one that has no text, a password, or nothing right, says so" do
      assert {:error, "There is no text in it" <> _} = read_pdf(one_page("0 0 10 10 re f"))
      assert {:error, "It is not a PDF" <> _} = read_pdf("%PDF-1.4 nothing")

      protected = pdf([{1, "<< /Type /Catalog >>"}], "<< /Root 1 0 R /Encrypt 9 0 R >>")
      assert {:error, "It is protected" <> _} = read_pdf(protected)
    end

    test "one that goes around in circles ends" do
      loop =
        pdf([
          {1, "<< /Type /Catalog /Pages 2 0 R >>"},
          {2, "<< /Type /Pages /Kids [2 0 R] >>"},
          {3, "3 0 R"}
        ])

      assert {:error, "There is no text" <> _} = read_pdf(loop)
    end

    test "a small one that becomes huge does not take the memory of the server" do
      zeros = :zlib.compress(:binary.copy(<<0>>, 700_000_000))

      drawing =
        "<< /Filter /FlateDecode /Length #{byte_size(zeros)} >>\nstream\n#{zeros}\nendstream"

      data =
        pdf([
          {1, "<< /Type /Catalog /Pages 2 0 R >>"},
          {2, "<< /Type /Pages /Kids [3 0 R] >>"},
          {3, "<< /Type /Page /Contents 4 0 R >>"},
          {4, drawing}
        ])

      assert read_pdf(data) == {:error, "It is too large to read."}
    end

    test "cut anywhere, it is never a crash" do
      data = File.read!(Path.join(@samples, "invoice.pdf"))

      for part <- 1..12 do
        assert {result, _} = read_pdf(binary_part(data, 0, div(byte_size(data) * part, 13)))
        assert result in [:ok, :error]
      end
    end
  end

  describe "Word" do
    defp docx(body) do
      xml = ~s(<?xml version="1.0"?><w:document xmlns:w="x"><w:body>#{body}</w:body></w:document>)
      files = [{~c"word/document.xml", xml}, {~c"word/styles.xml", "<x/>"}]
      {:ok, {_name, data}} = :zip.create(~c"a.docx", files, [:memory])
      data
    end

    test "has titles, paragraphs and tables" do
      data =
        docx("""
        <w:p><w:pPr><w:pStyle w:val="Heading2"/></w:pPr><w:r><w:t>Terms</w:t></w:r></w:p>
        <w:p><w:r><w:t xml:space="preserve">Pay in </w:t></w:r><w:r><w:t>30 days &amp; no more</w:t></w:r></w:p>
        <w:tbl><w:tr><w:tc><w:p><w:r><w:t>Pro</w:t></w:r></w:p></w:tc></w:tr></w:tbl>
        """)

      assert {:ok, [{nil, text}]} = Reader.read(@docx, data)
      assert text =~ "## Terms\n\nPay in 30 days & no more"
      assert text =~ "Pro"
    end

    test "keeps the files that are not compressed" do
      xml = "<w:p><w:r><w:t>Plain</w:t></w:r></w:p>"
      options = [:memory, compress: []]
      {:ok, {_name, data}} = :zip.create(~c"a.docx", [{~c"word/document.xml", xml}], options)
      assert Reader.read(@docx, data) == {:ok, [{nil, "Plain"}]}
    end

    test "a small one that becomes huge does not take the memory of the server" do
      assert " " |> :binary.copy(700_000_000) |> docx() |> then(&Reader.read(@docx, &1)) ==
               {:error, "It is too large to read."}
    end

    test "cut anywhere, it is never a crash" do
      data = docx("<w:p><w:r><w:t>Text</w:t></w:r></w:p>")

      for size <- 0..(byte_size(data) - 1)//7,
          do: assert({:error, _text} = Reader.read(@docx, binary_part(data, 0, size)))
    end

    test "that is not one says so" do
      assert Reader.read(@docx, "PK nothing") ==
               {:error, "It is not a Word document that can be read."}
    end
  end

  describe "texts" do
    test "HTML has no code, and keeps its titles and lists" do
      html = """
      <html><head><title>Help</title><script>var a = "<p>no</p>"</script></head>
      <body><!-- no --><h2>Plans</h2><p>From &euro;10&#8211;20</p><ul><li>One<li>Two</ul></body></html>
      """

      assert {:ok, [{nil, text}]} = Reader.read("text/html", html)
      assert text =~ "## Plans"
      assert text =~ "From \u20AC10\u201320"
      assert text =~ "- One\n- Two"
      refute text =~ "no"
    end

    test "are read also when an old program saved them" do
      assert Reader.read("text/plain", <<0xEF, 0xBB, 0xBF, "caf", 0xC3, 0xA9, 0>>) ==
               {:ok, [{nil, "caf\u00E9"}]}

      assert Reader.read("text/plain", <<"caf", 0xE9>>) == {:ok, [{nil, "caf\u00E9"}]}
    end

    test "an image is not one" do
      refute Reader.reads?("image/png")
      assert {:error, "Only PDF, Word" <> _} = Reader.read("image/png", png())
    end
  end
end
