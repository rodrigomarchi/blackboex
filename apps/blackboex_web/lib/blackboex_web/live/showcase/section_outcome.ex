defmodule BlackboexWeb.Showcase.Sections.Outcome do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Button
  import BlackboexWeb.Components.Shared.Outcome
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <div class="max-w-md space-y-3">
    <.outcome tone="success" icon="hero-check" title="The flow works now">
      It went to the end with the input that failed.
    </.outcome>
    <.outcome tone="error" icon="hero-exclamation-triangle" title="This execution failed">
      The service did not answer.
      <:actions>
        <.button size="sm">Run again</.button>
      </:actions>
    </.outcome>
    <.outcome tone="warning" icon="hero-hand-raised" title="It stopped before a call">
      There is no saved answer for it.
    </.outcome>
    <.outcome tone="ai" icon="hero-arrow-path" busy title="Testing the fix" />
  </div>
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0)

    ~H"""
    <.section_header
      title="Outcome"
      description="How something ended, in one look: an icon, a title and what to do next."
      module="BlackboexWeb.Components.Shared.Outcome"
    />
    <div class="space-y-10">
      <.showcase_block title="Tones" code={@code_0}>
        <div class="max-w-md space-y-3">
          <.outcome tone="success" icon="hero-check" title="The flow works now">
            It went to the end with the input that failed.
          </.outcome>
          <.outcome tone="error" icon="hero-exclamation-triangle" title="This execution failed">
            The service did not answer.
            <:actions>
              <.button size="sm">Run again</.button>
            </:actions>
          </.outcome>
          <.outcome tone="warning" icon="hero-hand-raised" title="It stopped before a call">
            There is no saved answer for it.
          </.outcome>
          <.outcome tone="ai" icon="hero-arrow-path" busy title="Testing the fix" />
        </div>
      </.showcase_block>
    </div>
    """
  end
end
