defmodule BlackboexWeb.ErrorHTMLTest do
  use BlackboexWeb.ConnCase, async: true

  import Phoenix.Template, only: [render_to_string: 4]

  defp page(status, assigns \\ []),
    do: render_to_string(BlackboexWeb.ErrorHTML, status, "html", assigns)

  test "says what happened, and has a way out" do
    assert page("404") =~ "This page is not here"
    assert page("404", what: :file) =~ "This file is not here"
    assert page("500") =~ "Something went wrong here"
    assert page("403") =~ "This did not work"
    for status <- ~w(403 404 500), do: assert(page(status) =~ ~s(href="/"))
  end

  test "an address that does not exist has the whole page", %{conn: conn} do
    body = conn |> get("/nothing/here/at/all") |> html_response(404)

    assert body =~ "app.css"
    assert body =~ "This page is not here"
  end
end
