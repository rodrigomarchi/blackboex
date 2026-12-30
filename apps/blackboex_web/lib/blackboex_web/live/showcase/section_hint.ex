defmodule BlackboexWeb.Showcase.Sections.Hint do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <div class="space-y-2">
    <.hint>The time follows daylight saving.</.hint>
    <.hint icon="hero-globe-alt-mini">Lisbon</.hint>
    <.hint tone="warning">Months without that day are skipped.</.hint>
    <.hint tone="error">Choose a time zone of the list.</.hint>
  </div>
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0)

    ~H"""
    <.section_header
      title="Hint"
      description="A short line of help, warning or error next to what it is about."
      module="BlackboexWeb.Components.Shared.Hint"
    />
    <div class="space-y-10">
      <.showcase_block title="Tones" code={@code_0}>
        <div class="space-y-2">
          <.hint>The time follows daylight saving.</.hint>
          <.hint icon="hero-globe-alt-mini">Lisbon</.hint>
          <.hint tone="warning">Months without that day are skipped.</.hint>
          <.hint tone="error">Choose a time zone of the list.</.hint>
        </div>
      </.showcase_block>
    </div>
    """
  end
end
