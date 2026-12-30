defmodule BlackboexWeb.Showcase.Sections.FormSection do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.FormSection
  import BlackboexWeb.Components.Shared.Panel
  import BlackboexWeb.Components.UI.InlineInput
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.panel variant="divided" padding="none">
    <.form_section title="Time zone" icon="hero-globe-alt" icon_class="text-accent-sky">
      <.form_choice label="Where">
        <.inline_input name="timezone" value="Europe/Lisbon" />
      </.form_choice>
    </.form_section>
    <.form_section title="Notes" icon="hero-pencil">
      <.inline_input name="notes" value="" placeholder="Anything" />
    </.form_section>
  </.panel>
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0)

    ~H"""
    <.section_header
      title="Form Section"
      description="Parts of a long form: the title at the left and the fields at the right."
      module="BlackboexWeb.Components.Shared.FormSection"
    />
    <div class="space-y-10">
      <.showcase_block title="In a panel" code={@code_0}>
        <.panel variant="divided" padding="none">
          <.form_section title="Time zone" icon="hero-globe-alt" icon_class="text-accent-sky">
            <.form_choice label="Where">
              <.inline_input name="timezone" value="Europe/Lisbon" />
            </.form_choice>
          </.form_section>
          <.form_section title="Notes" icon="hero-pencil">
            <.inline_input name="notes" value="" placeholder="Anything" />
          </.form_section>
        </.panel>
      </.showcase_block>
    </div>
    """
  end
end
