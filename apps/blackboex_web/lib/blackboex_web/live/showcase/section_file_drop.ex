defmodule BlackboexWeb.Showcase.Sections.FileDrop do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.FileDrop
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <form id="add-files" phx-change="choose_file" phx-submit="choose_file">
    <.file_drop upload={@uploads.files} />
  </form>
  """

  @code_1 ~S"""
  <.file_drop upload={@uploads.photo} compact hint="A photo of the receipt" />
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0, code_1: @code_1)

    ~H"""
    <.section_header
      title="File Drop"
      description="Where a person drops files or chooses them, with the ones that they chose and what is wrong with each one."
      module="BlackboexWeb.Components.Shared.FileDrop"
    />
    <div class="space-y-10">
      <.showcase_block title="Many files" code={@code_0}>
        <form id="showcase-files" phx-change="choose_file" phx-submit="choose_file">
          <.file_drop upload={@uploads.files} />
        </form>
      </.showcase_block>
      <.showcase_block title="Compact, for one file" code={@code_1}>
        <form
          id="showcase-photo"
          phx-change="choose_file"
          phx-submit="choose_file"
          class="max-w-sm"
        >
          <.file_drop upload={@uploads.photo} compact hint="A photo of the receipt" />
        </form>
      </.showcase_block>
    </div>
    """
  end
end
