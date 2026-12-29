defmodule BlackboexWeb.Showcase.Sections.Disclosure do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Showcase.Helpers
  import BlackboexWeb.Components.UI.Disclosure

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    ~H"""
    <.section_header
      title="Disclosure"
      description="A section that opens and closes. The browser keeps the state, so page updates never close it."
      module="BlackboexWeb.Components.UI.Disclosure"
    />
    <div class="space-y-10">
      <.showcase_block title="Closed">
        <.disclosure id="disclosure-closed" title="Advanced settings">
          <:description>Most people never need these.</:description>
          <.input name="example" type="text" label="Setting" value="" />
        </.disclosure>
      </.showcase_block>

      <.showcase_block title="Open, with a badge">
        <.disclosure id="disclosure-open" title="Generation" badge="2 set" open>
          <.input name="example" type="number" label="Temperature" value="0.2" />
        </.disclosure>
      </.showcase_block>
    </div>
    """
  end
end
