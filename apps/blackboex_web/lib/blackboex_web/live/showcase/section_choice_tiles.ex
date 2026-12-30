defmodule BlackboexWeb.Showcase.Sections.ChoiceTiles do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.ChoiceTiles
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.choice_tiles
    options={[
      {:hourly, "Hourly", "hero-clock"},
      {:daily, "Daily", "hero-sun"},
      {:weekly, "Weekly", "hero-calendar"}
    ]}
    selected={:daily}
    event="change"
    field="kind"
    label="Repeat"
  />
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0)

    ~H"""
    <.section_header
      title="Choice Tiles"
      description="Tiles with an icon, to choose one of a few options that deserve a picture."
      module="BlackboexWeb.Components.Shared.ChoiceTiles"
    />
    <div class="space-y-10">
      <.showcase_block title="Basic" code={@code_0}>
        <.choice_tiles
          options={[
            {:hourly, "Hourly", "hero-clock"},
            {:daily, "Daily", "hero-sun"},
            {:weekly, "Weekly", "hero-calendar"}
          ]}
          selected={:daily}
          event="change"
          field="kind"
          label="Repeat"
        />
      </.showcase_block>
    </div>
    """
  end
end
