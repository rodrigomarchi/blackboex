defmodule BlackboexWeb.Showcase.Sections.Switch do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.UI.Switch
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <div class="flex gap-4">
    <.switch checked label="Pause" phx-click="toggle" />
    <.switch checked={false} label="Resume" phx-click="toggle" />
    <.switch checked disabled label="Locked" />
  </div>
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0)

    ~H"""
    <.section_header
      title="Switch"
      description="On/off switch for something that changes at once, without a save button."
      module="BlackboexWeb.Components.UI.Switch"
    />
    <div class="space-y-10">
      <.showcase_block title="On and off" code={@code_0}>
        <div class="flex gap-4">
          <.switch checked label="Pause" phx-click="toggle" />
          <.switch checked={false} label="Resume" phx-click="toggle" />
          <.switch checked disabled label="Locked" />
        </div>
      </.showcase_block>
    </div>
    """
  end
end
