defmodule BlackboexWeb.Showcase.Sections.TextDiff do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.TextDiff
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.text_diff lines={[
    {:eq, ["name = input[\"name\"]"]},
    {:del, ["raise \"no mailbox\""]},
    {:ins, ["{%{\"to\" => input[\"email\"]}, state}"]}
  ]} />
  """

  @code_1 ~S"""
  <.text_diff lines={[
    {:eq, ~w(one two three four five six seven)},
    {:ins, ["eight"]}
  ]} />
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0, code_1: @code_1)

    ~H"""
    <.section_header
      title="Text Diff"
      description="The lines that changed in a text. Long parts without changes are folded."
      module="BlackboexWeb.Components.Shared.TextDiff"
    />
    <div class="space-y-10">
      <.showcase_block title="Changed lines" code={@code_0}>
        <.text_diff lines={[
          {:eq, ["name = input[\"name\"]"]},
          {:del, ["raise \"no mailbox\""]},
          {:ins, ["{%{\"to\" => input[\"email\"]}, state}"]}
        ]} />
      </.showcase_block>
      <.showcase_block title="Folded lines" code={@code_1}>
        <.text_diff lines={[
          {:eq, ~w(one two three four five six seven)},
          {:ins, ["eight"]}
        ]} />
      </.showcase_block>
    </div>
    """
  end
end
