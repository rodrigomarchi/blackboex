defmodule BlackboexWeb.Components.ConfirmDialogTest do
  use BlackboexWeb.ConnCase, async: true

  import BlackboexWeb.Components.ConfirmDialog

  alias Phoenix.LiveView.JS

  @moduletag :unit

  test "is a dialog with its question, what happens, and the focus inside" do
    html =
      render_component(&confirm_dialog/1, %{
        title: "Delete Orders?",
        description: "There is no way back.",
        on_confirm: JS.push("delete")
      })

    dialog = html |> LazyHTML.from_fragment() |> LazyHTML.query(~s([role="alertdialog"]))

    assert LazyHTML.attribute(dialog, "aria-modal") == ["true"]
    assert LazyHTML.attribute(dialog, "aria-label") == ["Delete Orders?"]
    assert LazyHTML.attribute(dialog, "aria-describedby") == ["confirm-dialog-description"]
    assert [mounted] = LazyHTML.attribute(dialog, "phx-mounted")
    assert mounted =~ "focus_first"

    assert html
           |> LazyHTML.from_fragment()
           |> LazyHTML.query("#confirm-dialog-description")
           |> LazyHTML.text() =~ "There is no way back."
  end
end
