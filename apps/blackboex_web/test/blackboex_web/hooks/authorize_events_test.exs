defmodule BlackboexWeb.Hooks.AuthorizeEventsTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  alias Blackboex.Organizations
  alias Blackboex.ProjectEnvVars
  alias Blackboex.Projects

  setup [:register_and_log_in_user, :create_org]

  setup %{conn: conn, org: org, project: project} do
    member = user_fixture()
    membership = org_member_fixture(%{org: org, user: member, role: :member})

    %{
      member: member,
      membership: membership,
      member_conn: log_in_user(conn, member),
      project_path: "/orgs/#{org.slug}/projects/#{project.slug}"
    }
  end

  describe "organization" do
    test "a member cannot change roles", ctx do
      {:ok, lv, _html} = live(ctx.member_conn, ~p"/orgs/#{ctx.org.slug}/members")

      html =
        render_hook(lv, "update_role", %{membership_id: ctx.membership.id, role: "owner"})

      assert html =~ "Not authorized."
      assert Organizations.get_user_membership(ctx.org, ctx.member).role == :member
    end

    test "an admin cannot become an owner", ctx do
      {:ok, _} = Organizations.update_member_role(ctx.membership, :admin)
      {:ok, lv, _html} = live(ctx.member_conn, ~p"/orgs/#{ctx.org.slug}/members")

      render_hook(lv, "update_role", %{membership_id: ctx.membership.id, role: "owner"})
      assert Organizations.get_user_membership(ctx.org, ctx.member).role == :admin
    end

    test "a member cannot remove members or invite", ctx do
      owner = Organizations.get_user_membership(ctx.org, ctx.user)
      {:ok, _} = Organizations.add_member(ctx.org, user_fixture(), :owner)
      {:ok, lv, _html} = live(ctx.member_conn, ~p"/orgs/#{ctx.org.slug}/members")

      assert render_hook(lv, "remove_member", %{id: owner.id}) =~ "Not authorized."
      assert Organizations.get_user_membership(ctx.org, ctx.user)

      invitation = %{invitation: %{email: "x@example.com", role: "admin"}}
      refute render_hook(lv, "send_invite", invitation) =~ "/invitations/"
    end

    test "a member cannot rename the organization, an admin can", ctx do
      path = ~p"/orgs/#{ctx.org.slug}/settings"
      params = %{organization: %{name: "Renamed"}}

      {:ok, lv, _html} = live(ctx.member_conn, path)
      assert render_hook(lv, "save", params) =~ "Not authorized."

      # The page is already open: the new role applies without a reload
      {:ok, _} = Organizations.update_member_role(ctx.membership, :admin)
      assert render_hook(lv, "save", params) =~ "Organization updated"
    end
  end

  describe "project" do
    setup ctx do
      project_membership =
        project_membership_fixture(%{project: ctx.project, user: ctx.member, role: :viewer})

      %{project_membership: project_membership}
    end

    test "a viewer cannot change project roles", ctx do
      {:ok, lv, _html} = live(ctx.member_conn, ctx.project_path <> "/settings/members")

      params = %{membership_id: ctx.project_membership.id, role: "admin"}
      assert render_hook(lv, "update_role", params) =~ "Not authorized."
      assert Projects.get_project_membership(ctx.project, ctx.member).role == :viewer
    end

    test "a viewer cannot create env vars", ctx do
      {:ok, lv, _html} = live(ctx.member_conn, ctx.project_path <> "/settings/env-vars")

      params = %{env_var: %{name: "TOKEN", value: "x"}}
      assert render_hook(lv, "create_env_var", params) =~ "Not authorized."
      assert ProjectEnvVars.list_env_vars(ctx.project.id) == []
    end

    test "a viewer cannot edit pages, an editor can", ctx do
      page = page_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project, content: "old"})
      path = ctx.project_path <> "/pages/#{page.slug}/edit"

      {:ok, lv, _html} = live(ctx.member_conn, path)
      assert render_hook(lv, "update_content", %{value: "new"}) =~ "Not authorized."
      assert Blackboex.Repo.reload!(page).content == "old"

      # The page is already open: the new role applies without a reload
      {:ok, _} = Projects.update_project_member_role(ctx.project_membership, :editor)
      render_hook(lv, "update_content", %{value: "new"})
      assert Blackboex.Repo.reload!(page).content == "new"
    end

    test "the screen says that a viewer only sees", ctx do
      {:ok, lv, _html} = live(ctx.member_conn, ctx.project_path <> "/tables")
      assert_has(lv, "[data-role=view-only]")

      {:ok, _} = Projects.update_project_member_role(ctx.project_membership, :editor)
      {:ok, lv, _html} = live(ctx.member_conn, ctx.project_path <> "/tables")
      refute_has(lv, "[data-role=view-only]")
    end

    test "a viewer sees the tables but changes nothing", ctx do
      table = table_fixture(%{project: ctx.project})
      row = row_fixture(table, %{"name" => "Ana"})
      path = ctx.project_path <> "/tables"

      for {url, event, params} <- [
            {path <> "/#{table.id}/columns", "save", %{}},
            {path <> "/#{table.id}", "save_row", %{}},
            {path <> "/#{table.id}", "import", %{}},
            {path <> "/#{table.id}", "delete_row", %{id: row.id}}
          ] do
        {:ok, lv, _html} = live(ctx.member_conn, url)
        assert render_hook(lv, event, params) =~ "Not authorized."
      end

      assert Blackboex.Tables.row_counts(ctx.project.id) == %{table.id => 1}
    end

    test "a viewer sees the forms and the chats but changes nothing", ctx do
      place = %{user: ctx.user, org: ctx.org, project: ctx.project}

      for {kind, interface} <- [{"form", form_fixture(place)}, {"chat", chat_fixture(place)}] do
        path = "#{ctx.project_path}/#{kind}s"

        for {url, event, params} <- [
              {path <> "/#{interface.id}", "save", %{}},
              {path <> "/#{interface.id}", "publish", %{}},
              {path <> "/#{interface.id}", "unpublish", %{}},
              {ctx.project_path <> "/flows/#{interface.flow_id}/edit", "create_interface",
               %{kind: kind}}
            ] do
          {:ok, lv, _html} = live(ctx.member_conn, url)
          assert render_hook(lv, event, params) =~ "Not authorized."
        end

        assert [%{published: true}] = Blackboex.Interfaces.list(ctx.project.id, kind)
      end
    end

    test "a viewer of a flow does not get the secret of its webhook", ctx do
      flow = flow_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project})
      {:ok, lv, _html} = live(ctx.member_conn, ctx.project_path <> "/flows/#{flow.id}/edit")
      render_hook(lv, "open_automation_drawer", %{})

      for event <- ~w(show_webhook_secret new_webhook_secret save_webhook_secret) do
        html = render_hook(lv, event, %{secret: "a-secret-of-somebody"})
        assert html =~ "Not authorized."
        refute html =~ flow.webhook_secret
      end

      assert Blackboex.Repo.reload!(flow).webhook_secret == flow.webhook_secret
    end

    test "a viewer cannot approve or discard a plan", ctx do
      page = page_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project})
      {:ok, lv, _html} = live(ctx.member_conn, ctx.project_path <> "/pages/#{page.slug}/edit")

      for event <- ~w(approve_plan discard_plan) do
        render_hook(lv, "lv:clear-flash", %{})
        assert render_hook(lv, event, %{}) =~ "Not authorized."
      end
    end

    test "an editor cannot confirm the archiving of an API", ctx do
      {:ok, _} = Projects.update_project_member_role(ctx.project_membership, :editor)
      api = api_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project})
      {:ok, lv, _html} = live(ctx.member_conn, ctx.project_path <> "/apis/#{api.slug}/edit/info")

      render_hook(lv, "request_confirm", %{action: "archive_api"})
      assert lv |> element("#confirm-dialog-accept") |> render_click() =~ "Not authorized."
      refute Blackboex.Repo.reload!(api).status == "archived"
    end
  end
end
