defmodule BlackboexWeb.OrgMemberLiveTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  alias Blackboex.Repo
  alias Blackboex.TwoSteps

  setup [:register_and_log_in_user, :create_org]

  setup %{org: org} do
    member = user_fixture()
    membership = org_member_fixture(%{org: org, user: member, role: :member})
    %{member: member, membership: membership}
  end

  describe "lists organization members with roles" do
    test "shows members with email and role", %{conn: conn, org: org, member: member} do
      {:ok, _lv, html} = live(conn, ~p"/orgs/#{org.slug}/members")

      assert html =~ member.email
      assert html =~ "member"
    end
  end

  describe "login in two steps" do
    test "an owner requires it, after turning on their own", ctx do
      %{conn: conn, org: org, user: owner} = ctx
      {:ok, view, _html} = live(conn, ~p"/orgs/#{org.slug}/members")
      assert view |> element("[data-role=two-steps]") |> render() =~ "0 of 2"
      assert_has(view, "[phx-click=require_two_steps][disabled]")
      assert render_click(view, "require_two_steps", %{}) =~ "First turn it on in your account"

      two_steps_fixture(%{user: owner})
      {:ok, view, _html} = live(conn, ~p"/orgs/#{org.slug}/members")
      view |> element("[phx-click=require_two_steps]") |> render_click()
      assert_has(view, "[phx-click=require_two_steps][aria-checked=true]")
      assert Repo.reload!(org).require_two_steps

      assert redirected_to(get(log_in_user(build_conn(), ctx.member), ~p"/orgs/#{org.slug}")) =~
               "two-steps"
    end

    test "an owner turns it off for who lost the phone", %{conn: conn, org: org} = ctx do
      two_steps_fixture(%{user: ctx.member})
      {:ok, view, _html} = live(conn, ~p"/orgs/#{org.slug}/members")
      view |> element("button", "Lost the phone") |> render_click()
      assert render(view) =~ "Turn off the two steps of #{ctx.member.email}?"
      render_click(view, "turn_off_two_steps", %{"id" => ctx.membership.id})
      refute TwoSteps.on?(ctx.member)
      refute_has(view, "button", "Lost the phone")
      assert render_click(view, "turn_off_two_steps", %{"id" => "x"}) =~ "You cannot change it"
    end

    test "other people neither see nor change it", %{org: org} = ctx do
      two_steps_fixture(%{user: ctx.member})

      {:ok, view, html} =
        live(log_in_user(build_conn(), ctx.member), ~p"/orgs/#{org.slug}/members")

      refute html =~ "Two steps"
      render_click(view, "require_two_steps", %{})
      refute Repo.reload!(org).require_two_steps
    end
  end

  describe "owner can edit member role" do
    test "updates role through inline select", %{conn: conn, org: org, membership: membership} do
      {:ok, lv, _html} = live(conn, ~p"/orgs/#{org.slug}/members")

      lv
      |> form("#role-form-#{membership.id}", %{membership_id: membership.id, role: "admin"})
      |> render_change()

      html = render(lv)
      assert html =~ "admin"
    end
  end

  describe "owner can remove member" do
    test "removes member when clicking Remove", %{
      conn: conn,
      org: org,
      membership: membership,
      member: member
    } do
      {:ok, lv, _html} = live(conn, ~p"/orgs/#{org.slug}/members")

      lv
      |> element("[phx-value-action='remove_member'][phx-value-id='#{membership.id}']")
      |> render_click()

      lv |> element("#confirm-dialog-accept") |> render_click()

      html = render(lv)
      refute html =~ member.email
    end
  end

  describe "cannot remove last owner" do
    test "shows error when trying to remove only owner", %{conn: conn, org: org, user: owner} do
      owner_membership = Blackboex.Organizations.get_user_membership(org, owner)
      {:ok, lv, _html} = live(conn, ~p"/orgs/#{org.slug}/members")

      lv
      |> element("[phx-value-action='remove_member'][phx-value-id='#{owner_membership.id}']")
      |> render_click()

      lv |> element("#confirm-dialog-accept") |> render_click()

      assert has_element?(lv, "#flash-error", "Cannot remove the last owner")
    end
  end

  describe "cannot demote last owner" do
    test "shows the role as text instead of a select", %{conn: conn, org: org, user: owner} do
      owner_membership = Blackboex.Organizations.get_user_membership(org, owner)
      {:ok, lv, _html} = live(conn, ~p"/orgs/#{org.slug}/members")

      refute_has(lv, "#role-form-#{owner_membership.id}")

      html =
        render_hook(lv, "update_role", %{membership_id: owner_membership.id, role: "member"})

      assert html =~ "An organization needs an owner"
      assert Blackboex.Organizations.get_user_membership(org, owner).role == :owner
    end
  end

  describe "member cannot edit roles" do
    test "member without privilege does not see edit buttons", %{
      conn: conn,
      org: org,
      member: member
    } do
      member_conn = log_in_user(conn, member)
      {:ok, _lv, html} = live(member_conn, ~p"/orgs/#{org.slug}/members")

      refute html =~ "role-form"
      refute html =~ "phx-value-action=\"remove_member\""
    end
  end

  describe "invite member" do
    test "owner sees the Invite member button", %{conn: conn, org: org} do
      {:ok, _lv, html} = live(conn, ~p"/orgs/#{org.slug}/members")
      assert html =~ "Invite member"
    end

    test "non-owner does not see the button", %{conn: conn, org: org, member: member} do
      member_conn = log_in_user(conn, member)
      {:ok, _lv, html} = live(member_conn, ~p"/orgs/#{org.slug}/members")
      refute html =~ "Invite member"
    end

    test "submitting the invite form creates an invitation and shows its link", %{
      conn: conn,
      org: org
    } do
      {:ok, lv, _html} = live(conn, ~p"/orgs/#{org.slug}/members")
      lv |> element("button", "Invite member") |> render_click()

      html =
        lv
        |> form("#invite-form",
          invitation: %{email: "newbie@example.com", role: "member"}
        )
        |> render_submit()

      assert [_, token] = Regex.run(~r{/invitations/([\w-]+)}, html)
      assert {:ok, _lv, _html} = live(build_conn(), ~p"/invitations/#{token}")

      assert Blackboex.Repo.get_by(Blackboex.Organizations.Invitation,
               organization_id: org.id,
               email: "newbie@example.com"
             )
    end
  end
end
