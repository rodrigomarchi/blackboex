defmodule BlackboexWeb.Showcase.Sections.Document do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.Markdown, only: [document: 1]
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.document id="process" content={@page.content} />
  """

  @content """
  ## How a request is approved

  The team fills in a form, and a person decides.

  > [!TIP]
  > Write a note, so the team knows why.

  ```mermaid
  flowchart LR
    Form --> Decide{Approve?}
    Decide -->|yes| Buy
    Decide -->|no| Tell[Tell the team]
  ```
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0, content: @content)

    ~H"""
    <.section_header
      title="Document"
      description="Markdown to read as a page, with titles to link to, notes and diagrams."
      module="BlackboexWeb.Components.Shared.Markdown"
    />
    <div class="space-y-10">
      <.showcase_block title="Basic" code={@code_0}>
        <.document id="showcase-document" content={@content} />
      </.showcase_block>
    </div>
    """
  end
end
