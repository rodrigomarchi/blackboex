defmodule BlackboexWeb.Components.Interfaces.ResultView do
  @moduledoc """
  What a flow gave, for the person who started it. One text is an answer to read, and more than
  that is a list of data.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Shared.DataView
  import BlackboexWeb.Components.Shared.Markdown

  alias Blackboex.Interfaces

  attr :output, :any, required: true

  attr :file_path, :any,
    default: nil,
    doc: "the address of a file, by its reference"

  @spec result_view(map()) :: Phoenix.LiveView.Rendered.t()
  def result_view(%{output: output} = assigns) when output in [nil, "", %{}, []] do
    ~H"""
    <p class="text-sm text-muted-foreground">Done.</p>
    """
  end

  def result_view(assigns) do
    assigns = assign(assigns, :text, Interfaces.result_text(assigns.output))

    ~H"""
    <.markdown :if={@text} content={@text} class="chat-markdown text-sm leading-relaxed" />
    <.data_view :if={!@text} data={@output} file_path={@file_path} />
    """
  end
end
