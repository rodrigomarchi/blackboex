defmodule BlackboexWeb.ProjectLive.ApiKeyShowTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  setup [:register_and_log_in_user, :create_org_and_api]

  test "asks for confirmation, then revokes the key", %{conn: conn, org: org, api: api} do
    {_plain_key, key} = api_key_fixture(api)
    project = Blackboex.Projects.get_default_project(org.id)

    {:ok, lv, _html} =
      live(conn, ~p"/orgs/#{org.slug}/projects/#{project.slug}/settings/api-keys/#{key.id}")

    lv |> element("button", "Revoke") |> render_click()
    refute Blackboex.Repo.reload!(key).revoked_at

    lv |> element("#confirm-dialog-accept") |> render_click()
    assert Blackboex.Repo.reload!(key).revoked_at
    refute_has(lv, "#confirm-dialog-accept")
  end

  test "does nothing when the person cancels", %{conn: conn, org: org, api: api} do
    {_plain_key, key} = api_key_fixture(api)
    project = Blackboex.Projects.get_default_project(org.id)

    {:ok, lv, _html} =
      live(conn, ~p"/orgs/#{org.slug}/projects/#{project.slug}/settings/api-keys/#{key.id}")

    lv |> element("button", "Revoke") |> render_click()
    lv |> element("button", "Cancel") |> render_click()

    refute_has(lv, "#confirm-dialog-accept")
    refute Blackboex.Repo.reload!(key).revoked_at
  end
end
