defmodule BlackboexWeb.Showcase.Sections.ItemPicker do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.ItemPicker
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.item_picker
    id="picker-list"
    items={[
      %{id: "1", name: "Lead Scoring", description: "Scores a contact"},
      %{id: "2", name: "Data Pipeline", description: "Moves data each night"}
    ]}
    placeholder="Search flows"
    icon="hero-arrow-path"
    color="accent-violet"
  />
  """

  @code_1 ~S"""
  <.item_picker
    id="picker-chosen"
    items={[]}
    selected={%{id: "1", name: "Lead Scoring", description: "Scores a contact"}}
    icon="hero-arrow-path"
    color="accent-violet"
  />
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0, code_1: @code_1)

    ~H"""
    <.section_header
      title="Item Picker"
      description="Chooses one item of a long list by its name."
      module="BlackboexWeb.Components.Shared.ItemPicker"
    />
    <div class="space-y-10">
      <.showcase_block title="Choosing" code={@code_0}>
        <.item_picker
          id="picker-list"
          items={[
            %{id: "1", name: "Lead Scoring", description: "Scores a contact"},
            %{id: "2", name: "Data Pipeline", description: "Moves data each night"}
          ]}
          placeholder="Search flows"
          icon="hero-arrow-path"
          color="accent-violet"
        />
      </.showcase_block>

      <.showcase_block title="Chosen" code={@code_1}>
        <.item_picker
          id="picker-chosen"
          items={[]}
          selected={%{id: "1", name: "Lead Scoring", description: "Scores a contact"}}
          icon="hero-arrow-path"
          color="accent-violet"
        />
      </.showcase_block>
    </div>
    """
  end
end
