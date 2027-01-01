defmodule BlackboexWeb.UserLive.TwoStepsTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  alias Blackboex.TwoSteps
  alias Blackboex.TwoSteps.Codes

  defp write(view, event, code),
    do: view |> form("#form-#{event}", %{code: code}) |> render_submit()

  # What a person types in the app
  defp code_on_screen(view) do
    key =
      view
      |> element("[data-role=key]")
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.text()

    key |> Base.decode32!(padding: false) |> Codes.code()
  end

  test "somebody turns it on, keeps the codes, changes them and turns it off", %{conn: conn} do
    user = user_fixture()
    conn = log_in_user(conn, user)
    {:ok, view, _html} = live(conn, ~p"/users/settings")
    assert view |> element("[data-role=two-steps]") |> render() =~ "Off"

    {:ok, view, _html} = live(conn, ~p"/users/settings/two-steps")
    assert_has(view, "svg[role=img] path")
    assert write(view, "turn_on", "000000") =~ "This code is not right"
    refute TwoSteps.on?(user)

    html = write(view, "turn_on", code_on_screen(view))
    assert html =~ "Login in two steps is on"

    [code | _] =
      codes = Regex.scan(~r/[a-z0-9]{5}-[a-z0-9]{5}(?=\s*<\/li>)/, html) |> List.flatten()

    assert length(codes) == 10

    # Only once
    html = view |> element("button", "I kept them") |> render_click()
    refute html =~ code
    assert html =~ "10 of 10"

    assert write(view, "new_codes", "wrong") =~ "This code is not right"
    html = write(view, "new_codes", code)
    assert_has(view, "[data-role=recovery-codes]")
    refute html =~ code
    view |> element("button", "I kept them") |> render_click()

    {:ok, other, _html} = live(conn, ~p"/users/settings")
    assert other |> element("[data-role=two-steps]") |> render() =~ "On:"

    assert write(view, "turn_off", app_code(user)) =~ "is off"
    refute TwoSteps.on?(user)
    assert_has(view, "[data-role=setup]")
  end

  test "asks for the password again after some time", %{conn: conn} do
    ago = DateTime.add(DateTime.utc_now(), -11, :minute)
    conn = log_in_user(conn, user_fixture(), token_authenticated_at: ago)

    assert {:error, {:redirect, %{to: "/users/log-in"}}} =
             live(conn, ~p"/users/settings/two-steps")
  end

  test "who does not have it turns it on before entering an organization that needs it", ctx do
    %{user: owner} = two_steps_fixture()
    org = org_fixture(%{user: owner, name: "Acme"})
    member = user_fixture()
    org_member_fixture(%{org: org, user: member, role: :admin})
    {:ok, _org} = TwoSteps.set_required(org, owner, true)
    conn = log_in_user(ctx.conn, member)

    assert redirected_to(get(conn, ~p"/orgs/#{org.slug}")) == "/users/settings/two-steps"
    {:ok, view, _html} = live(conn, ~p"/users/settings/two-steps")
    assert view |> element("[data-role=required]") |> render() =~ "Acme needs it"

    write(view, "turn_on", code_on_screen(view))
    assert {:ok, _view, _html} = live(conn, ~p"/orgs/#{org.slug}/projects")
  end
end
