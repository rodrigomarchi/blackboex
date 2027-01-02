defmodule BlackboexWeb.Components.FlowEditor.StartHint do
  @moduledoc """
  Says how a step uses what started the flow, when other steps ran before it.
  """
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.InlineCode

  attr :rest, :global

  @spec start_hint(map()) :: Phoenix.LiveView.Rendered.t()
  def start_hint(assigns) do
    ~H"""
    <.hint icon="hero-play-mini" {@rest}>
      <.inline_code>{"{{state.start.name}}"}</.inline_code>
      is a value that started the flow, in any step.
    </.hint>
    """
  end
end
