defmodule BlackboexWeb.Plugs.RefuseNullTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :unit

  test "an address with a null character is a bad request, and others go on", %{conn: conn} do
    assert conn |> get("/f/a%00b") |> response(400)
    assert conn |> get("/users/log-in?email=%00") |> response(400)
    assert conn |> get("/users/log-in?email=100%25") |> response(200)
  end
end
