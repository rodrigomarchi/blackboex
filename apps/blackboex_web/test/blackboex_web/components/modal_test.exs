defmodule BlackboexWeb.Components.ModalTest do
  use BlackboexWeb.ConnCase, async: true

  import BlackboexWeb.Components.Modal
  import Phoenix.Component

  @moduletag :unit

  test "the panel is exposed as a modal dialog named by its title" do
    assigns = %{}

    html =
      rendered_to_string(~H"""
      <.modal show on_close="close" title="Create Page">body</.modal>
      """)

    assert html =~ ~s(role="dialog")
    assert html =~ ~s(aria-modal="true")
    assert html =~ ~s(aria-label="Create Page")
    assert html =~ ~s(phx-hook="Phoenix.FocusWrap")
    assert html =~ ~s(id="modal-body" phx-mounted=)
  end
end
