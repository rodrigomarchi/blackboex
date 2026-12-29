defmodule BlackboexWeb.PageControllerTest do
  use BlackboexWeb.ConnCase, async: true

  import Ecto.Query, only: [where: 2]

  test "GET / redirects to the login page when not authenticated", %{conn: conn} do
    assert conn |> get(~p"/") |> redirected_to() == ~p"/users/log-in"
  end

  test "GET / opens the account settings of a user without organizations", %{conn: conn} do
    %{conn: conn, user: user} = register_and_log_in_user(%{conn: conn})
    Blackboex.Repo.delete_all(where(Blackboex.Organizations.Membership, user_id: ^user.id))

    conn = get(conn, ~p"/")
    assert redirected_to(conn) == ~p"/users/settings"
    assert {:ok, _view, html} = live(recycle(conn), ~p"/users/settings")
    assert html =~ user.email
  end

  test "GET / redirects to org/project for authenticated user", %{conn: conn} do
    %{conn: conn, user: user} = register_and_log_in_user(%{conn: conn})

    [org | _] = Blackboex.Organizations.list_user_organizations(user)
    project = Blackboex.Projects.get_default_project(org.id)

    conn = get(conn, ~p"/")

    assert redirected_to(conn) == "/orgs/#{org.slug}/projects/#{project.slug}"
  end
end
