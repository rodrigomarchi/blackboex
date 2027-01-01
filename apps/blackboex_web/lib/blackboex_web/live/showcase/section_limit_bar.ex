defmodule BlackboexWeb.Showcase.Sections.LimitBar do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.LimitBar
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.limit_bar
    :for={{level, percent} <- [ok: 42, near: 86, reached: 100]}
    status={%{level: level, percent: percent, spent: percent * 100_000, limit: 10_000_000}}
    class="mb-4 max-w-sm"
  />
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0)

    ~H"""
    <.section_header
      title="Limit Bar"
      description="How much of a monthly limit of AI is gone."
      module="BlackboexWeb.Components.Shared.LimitBar"
    />
    <.showcase_block title="Example" code={@code_0}>
      <.limit_bar
        :for={{level, percent} <- [ok: 42, near: 86, reached: 100]}
        status={%{level: level, percent: percent, spent: percent * 100_000, limit: 10_000_000}}
        class="mb-4 max-w-sm"
      />
    </.showcase_block>
    """
  end
end
