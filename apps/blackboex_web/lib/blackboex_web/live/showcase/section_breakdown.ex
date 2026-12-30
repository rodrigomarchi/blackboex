defmodule BlackboexWeb.Showcase.Sections.Breakdown do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.Breakdown
  import BlackboexWeb.Showcase.Helpers

  @rows [
    %{
      key: "a",
      name: "Answer support questions",
      icon: "hero-arrow-path",
      color: "accent-violet",
      amount: 42,
      value: "$4.20",
      detail: "120 calls"
    },
    %{
      key: "b",
      name: "Quote an order",
      icon: "hero-arrow-path",
      color: "accent-violet",
      amount: 15,
      value: "$1.50",
      detail: "31 calls"
    }
  ]

  @code_0 ~S"""
  <.breakdown
    id="by-flow"
    title="Flows"
    icon="hero-arrow-path"
    icon_class="text-accent-violet"
    rows={@rows}
    empty="No flow asks an AI model."
  />
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0, rows: @rows)

    ~H"""
    <.section_header
      title="Breakdown"
      description="Where a total comes from: one row for each part, with a bar of its share of the largest one."
      module="BlackboexWeb.Components.Shared.Breakdown"
    />
    <div class="space-y-10">
      <.showcase_block title="Example" code={@code_0}>
        <.breakdown
          id="showcase-breakdown"
          title="Flows"
          icon="hero-arrow-path"
          icon_class="text-accent-violet"
          rows={@rows}
          empty="No flow asks an AI model."
        />
      </.showcase_block>
    </div>
    """
  end
end
