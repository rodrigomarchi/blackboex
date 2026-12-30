defmodule Blackboex.Files.ContentType do
  @moduledoc """
  What a file is. The person who sends it can say anything, so images and PDF files are known by
  their first bytes, and one that only has the name of an image is not one.
  """

  @kinds ~w(image pdf document other)

  @documents ~w(
    application/json application/msword application/rtf application/vnd.ms-excel
    application/vnd.ms-powerpoint application/vnd.oasis.opendocument.spreadsheet
    application/vnd.oasis.opendocument.text application/xml
    application/vnd.openxmlformats-officedocument.presentationml.presentation
    application/vnd.openxmlformats-officedocument.spreadsheetml.sheet
    application/vnd.openxmlformats-officedocument.wordprocessingml.document
  )

  @images ~w(image/png image/jpeg image/gif image/webp)

  @type kind :: String.t()

  @doc "`image`, `pdf`, `document` (texts, sheets and Office files) and `other`."
  @spec kinds() :: [kind()]
  def kinds, do: @kinds

  @spec detect(String.t(), binary()) :: String.t()
  def detect(name, first_bytes) do
    by_name = MIME.from_path(name)

    cond do
      type = signature(first_bytes) -> type
      by_name in ["application/pdf" | @images] -> "application/octet-stream"
      true -> by_name
    end
  end

  @spec kind(String.t()) :: kind()
  def kind(type) when type in @images, do: "image"
  def kind("application/pdf"), do: "pdf"
  def kind("text/" <> _text), do: "document"
  def kind(type) when type in @documents, do: "document"
  def kind(_type), do: "other"

  @doc "Whether a browser can show it inside a page without danger."
  @spec safe_inline?(String.t()) :: boolean()
  def safe_inline?(type), do: kind(type) in ~w(image pdf)

  @doc "Whether the content is a text to read."
  @spec text?(String.t()) :: boolean()
  def text?("text/" <> _text), do: true
  def text?(type), do: type in ~w(application/json application/xml)

  @doc "What the `accept` of an HTML input needs for some kinds."
  @spec extensions([kind()]) :: [String.t()]
  def extensions(kinds), do: Enum.flat_map(kinds, &kind_extensions/1)

  defp kind_extensions("image"), do: ~w(.png .jpg .jpeg .gif .webp)
  defp kind_extensions("pdf"), do: ~w(.pdf)

  defp kind_extensions("document"),
    do: ~w(.txt .csv .md .json .xml .doc .docx .xls .xlsx .ppt .pptx .odt .ods .rtf)

  defp kind_extensions("other"), do: []

  defp signature(<<0x89, "PNG", 0x0D, 0x0A, 0x1A, 0x0A, _rest::binary>>), do: "image/png"
  defp signature(<<0xFF, 0xD8, 0xFF, _rest::binary>>), do: "image/jpeg"
  defp signature("GIF87a" <> _rest), do: "image/gif"
  defp signature("GIF89a" <> _rest), do: "image/gif"
  defp signature(<<"RIFF", _size::32, "WEBP", _rest::binary>>), do: "image/webp"
  defp signature("%PDF-" <> _rest), do: "application/pdf"
  defp signature(_bytes), do: nil
end
