defmodule BlackboexWeb.Components.UI.DisclosureTest do
  use BlackboexWeb.ConnCase, async: true

  import BlackboexWeb.Components.UI.Disclosure
  import Phoenix.Component

  @moduletag :unit

  test "starts closed and lets the browser keep its state" do
    assigns = %{}

    html =
      rendered_to_string(~H"""
      <.disclosure id="more" title="Advanced">body</.disclosure>
      """)

    assert html =~ ~s(<details id="more")
    refute html =~ " open"
    assert html =~ "ignore_attrs"
    assert html =~ "Advanced"
    assert html =~ "body"
  end

  test "opens with a badge and a description" do
    assigns = %{}

    html =
      rendered_to_string(~H"""
      <.disclosure id="more" title="Advanced" badge="2 set" open>
        <:description>Rarely needed</:description>
        body
      </.disclosure>
      """)

    assert html =~ ~s(<details id="more" open)
    assert html =~ "2 set"
    assert html =~ "Rarely needed"
  end
end
