defmodule BlackboexWeb.Showcase.Sections.FileChip do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.FileChip
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.file_chip file={@file} />
  <.file_chip file={@file} size="sm" />
  """

  @code_1 ~S"""
  <.file_chips files={@files} />
  """

  @code_2 ~S"""
  <.file_picture type="application/pdf" />
  """

  @files [
    %{"file_id" => "1", "name" => "logo.png", "type" => "image/png", "size" => 24_821},
    %{"file_id" => "2", "name" => "invoice.pdf", "type" => "application/pdf", "size" => 50_128},
    %{"file_id" => "3", "name" => "people.csv", "type" => "text/csv", "size" => 1_830_000},
    %{"file_id" => "4", "name" => "backup.zip", "type" => "application/zip", "size" => 900}
  ]

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns =
      assign(assigns,
        code_0: @code_0,
        code_1: @code_1,
        code_2: @code_2,
        files: @files,
        path: fn _file -> "/images/logo_icon.svg" end
      )

    ~H"""
    <.section_header
      title="File Chip"
      description="A file inside a text, a row or a message. A click opens it, and an image shows itself."
      module="BlackboexWeb.Components.Shared.FileChip"
    />
    <div class="space-y-10">
      <.showcase_block title="Sizes" code={@code_0}>
        <div class="flex items-center gap-3">
          <.file_chip file={hd(@files)} path={@path} />
          <.file_chip file={hd(@files)} path={@path} size="sm" />
        </div>
      </.showcase_block>
      <.showcase_block title="Each kind of file" code={@code_1}>
        <.file_chips files={@files} path={@path} />
      </.showcase_block>
      <.showcase_block title="Only the picture" code={@code_2}>
        <div class="flex gap-3">
          <.file_picture :for={file <- @files} type={file["type"]} />
        </div>
      </.showcase_block>
    </div>
    """
  end
end
