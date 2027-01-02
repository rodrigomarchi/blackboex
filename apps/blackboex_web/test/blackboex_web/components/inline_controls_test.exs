defmodule BlackboexWeb.Components.InlineControlsTest do
  @moduledoc """
  The browser only sends the change of a control that is inside of a form. `render_click/3` with the
  name of the event does not see this, so these tests look at the HTML.
  """
  use BlackboexWeb.ConnCase, async: true

  @moduletag :unit

  alias BlackboexWeb.Components.UI.InlineInput
  alias BlackboexWeb.Components.UI.InlineSelect

  @change %{"phx-change": "set", "phx-value-id": "7"}

  defp all(html, selector), do: html |> LazyHTML.from_fragment() |> LazyHTML.query(selector)

  test "a select that answers to a change is inside of its form" do
    html =
      render_component(&InlineSelect.inline_select/1, %{options: [{"A", "a"}], rest: @change})

    assert html |> all("form[phx-change=set][phx-value-id='7'] select[name=value]") |> Enum.any?()
    refute html |> all("select[phx-change]") |> Enum.any?()
  end

  test "Enter in an input sends the change, and does not leave the page" do
    html = render_component(&InlineInput.inline_input/1, %{name: "key", rest: @change})
    assert html |> all("form[phx-submit=set] input[name=key]") |> Enum.any?()
  end

  test "a control that does not answer to a change has no form" do
    rest = %{"phx-blur": "set"}
    html = render_component(&InlineInput.inline_input/1, %{rest: rest})
    refute html =~ "<form"
    assert html =~ ~s(phx-blur="set")
  end
end
