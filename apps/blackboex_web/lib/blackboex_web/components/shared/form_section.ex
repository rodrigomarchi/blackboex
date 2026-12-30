defmodule BlackboexWeb.Components.Shared.FormSection do
  @moduledoc """
  Parts of a long form. `<.form_section>` has its title at the left and its fields at the right;
  put them in `<.panel variant="divided" padding="none">`. `<.form_choice>` labels one choice.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.UI.SectionHeading

  attr :title, :string, required: true
  attr :icon, :string, required: true
  attr :icon_class, :string, default: "text-muted-foreground"
  slot :inner_block, required: true

  @spec form_section(map()) :: Phoenix.LiveView.Rendered.t()
  def form_section(assigns) do
    ~H"""
    <section class="grid gap-4 p-5 sm:grid-cols-[7.5rem_1fr]">
      <.section_heading
        icon={@icon}
        icon_class={"size-4 #{@icon_class}"}
        heading_class="text-sm font-semibold"
      >
        {@title}
      </.section_heading>
      <div class="min-w-0">{render_slot(@inner_block)}</div>
    </section>
    """
  end

  attr :label, :string, required: true
  slot :inner_block, required: true
  slot :actions

  @spec form_choice(map()) :: Phoenix.LiveView.Rendered.t()
  def form_choice(assigns) do
    ~H"""
    <div>
      <div class="mb-2 flex items-center justify-between">
        <p class="text-xs font-medium text-muted-foreground">{@label}</p>
        <div :if={@actions != []} class="flex gap-3">{render_slot(@actions)}</div>
      </div>
      {render_slot(@inner_block)}
    </div>
    """
  end
end
