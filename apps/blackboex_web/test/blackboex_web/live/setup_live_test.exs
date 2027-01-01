defmodule BlackboexWeb.SetupLiveTest do
  use BlackboexWeb.ConnCase, async: false

  @moduletag :liveview

  alias Blackboex.Accounts
  alias Blackboex.Organizations
  alias Blackboex.Settings

  @valid_attrs %{
    "email" => "admin@example.com",
    "password" => "supersecretpw1234",
    "org_name" => "Acme"
  }

  setup do
    Settings.invalidate_cache()
    on_exit(fn -> Settings.invalidate_cache() end)
  end

  defp submit(view, attrs), do: view |> form("#setup-form", setup: attrs) |> render_submit()

  test "asks only for the account and the organization, in the auth layout", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/setup")

    assert_has(view, "input[name='setup[email]']")
    assert_has(view, "input[name='setup[password]']")
    assert_has(view, "input[name='setup[org_name]']")
    refute html =~ "app-sidebar"
  end

  test "creates the account and logs in", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/setup")
    assert {:error, {:redirect, %{to: to}}} = submit(view, @valid_attrs)
    assert to =~ ~r{^/setup/finish\?token=}

    user = Accounts.get_user_by_email(@valid_attrs["email"])
    assert [%{name: "Acme"} = org] = Organizations.list_user_organizations(user)
    assert Settings.setup_completed?()

    conn = get(conn, to)
    assert redirected_to(conn) =~ "/orgs/#{org.slug}/projects/"
  end

  test "shows errors under the fields and keeps the values", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/setup")
    html = submit(view, %{@valid_attrs | "password" => "short"})

    assert html =~ "should be at least 12 character"
    assert html =~ @valid_attrs["email"]
    refute Settings.setup_completed?()
  end

  test "reports an organization name that is too long", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/setup")
    html = submit(view, %{@valid_attrs | "org_name" => String.duplicate("a", 101)})

    assert html =~ "100 characters"
    refute Settings.setup_completed?()
  end

  test "returns 404 once setup is complete", %{conn: conn} do
    instance_setting_fixture()
    assert get(conn, ~p"/setup").status == 404
  end
end
