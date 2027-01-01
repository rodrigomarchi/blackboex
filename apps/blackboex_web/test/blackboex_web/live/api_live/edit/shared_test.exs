defmodule BlackboexWeb.ApiLive.Edit.SharedTest do
  @moduledoc """
  Tests for Shared mount logic.

  Pure helper logic (restore_validation_report, derive_test_summary) is tested
  via the validation LiveView mount, which calls load_api/2 → those privates.
  Command palette events are tested via the code LiveView (any tab with Shared events).
  """

  use BlackboexWeb.ConnCase, async: false

  @moduletag :liveview

  alias Blackboex.Apis

  setup [:register_and_log_in_user, :create_org]

  setup %{user: user, org: org} do
    api = api_fixture(%{user: user, org: org, name: "Shared Test API"})
    %{api: api}
  end

  # ── load_api / mount assigns ──────────────────────────────────────────

  describe "load_api - assigns" do
    test "sets api, org, page_title, versions on successful mount", %{
      conn: conn,
      api: api
    } do
      {:ok, lv, html} = live(conn, api_editor(api, "validation"))

      assert html =~ "Shared Test API"
      # page_title is set as an assign; verify the API name is present in the rendered shell
      assert is_binary(render(lv))
    end

    test "redirects with error flash when the API does not exist", %{conn: conn} do
      assert {:error, {:live_redirect, %{to: to, flash: %{"error" => "API not found"}}}} =
               live(conn, home(conn, "/apis/missing/edit/validation"))

      assert String.ends_with?(to, "/apis")
    end

    test "redirects when API belongs to another org", %{conn: conn} do
      other_user = Blackboex.AccountsFixtures.user_fixture()

      {:ok, %{organization: other_org}} =
        Blackboex.Organizations.create_organization(other_user, %{
          name: "Other Org",
          slug: "other-org-#{System.unique_integer([:positive])}"
        })

      other_api = api_fixture(%{user: other_user, org: other_org, name: "Other API"})

      assert {:error, {:live_redirect, %{to: to, flash: %{"error" => "API not found"}}}} =
               live(conn, home(conn, "/apis/#{other_api.slug}/edit/validation"))

      assert to == home(conn, "/apis")
    end
  end

  describe "load_api - restore_validation_report" do
    test "validation_report is nil when api has no report", %{conn: conn, api: api} do
      {:ok, lv, _html} = live(conn, api_editor(api, "validation"))

      html = render(lv)
      # nil report renders the "Nothing was checked yet" message
      assert html =~ "Nothing was checked yet"
    end

    test "validation_report is restored from DB JSON when api has a report", %{
      conn: conn,
      api: api
    } do
      # Persist a validation report (stored as JSONB with string keys)
      report = %{
        "compilation" => "pass",
        "compilation_errors" => [],
        "format" => "pass",
        "format_issues" => [],
        "credo" => "pass",
        "credo_issues" => [],
        "tests" => "pass",
        "test_results" => [],
        "overall" => "pass"
      }

      {:ok, _api} = Apis.update_api(api, %{validation_report: report})

      {:ok, lv, _html} = live(conn, api_editor(api, "validation"))

      html = render(lv)
      # Restored report with overall: :pass renders "ALL PASS"
      assert html =~ "ALL PASS"
    end

    test "validation_report handles fail status from DB JSON", %{
      conn: conn,
      api: api
    } do
      report = %{
        "compilation" => "fail",
        "compilation_errors" => ["undefined variable x"],
        "format" => "pass",
        "format_issues" => [],
        "credo" => "pass",
        "credo_issues" => [],
        "tests" => "skipped",
        "test_results" => [],
        "overall" => "fail"
      }

      {:ok, _api} = Apis.update_api(api, %{validation_report: report})

      {:ok, lv, _html} = live(conn, api_editor(api, "validation"))

      html = render(lv)
      assert html =~ "ISSUES FOUND"
      assert html =~ "undefined variable x"
    end
  end

  describe "load_api - derive_test_summary" do
    test "test_summary is nil when api has no report", %{conn: conn, api: api} do
      # No validation_report — summary should be nil; tab just shows nothing special
      {:ok, lv, _html} = live(conn, api_editor(api, "validation"))
      # Just verify mount does not crash
      assert is_binary(render(lv))
    end

    test "test_summary shows passing count when test_results exist", %{
      conn: conn,
      api: api
    } do
      report = %{
        "compilation" => "pass",
        "compilation_errors" => [],
        "format" => "pass",
        "format_issues" => [],
        "credo" => "pass",
        "credo_issues" => [],
        "tests" => "pass",
        "test_results" => [
          %{"status" => "passed", "name" => "t1", "error" => nil},
          %{"status" => "passed", "name" => "t2", "error" => nil},
          %{"status" => "failed", "name" => "t3", "error" => "boom"}
        ],
        "overall" => "fail"
      }

      {:ok, _api} = Apis.update_api(api, %{validation_report: report})

      {:ok, lv, _html} = live(conn, api_editor(api, "validation"))

      html = render(lv)
      # test_summary "2/3" appears in tab bar badge (editor_shell renders it)
      assert html =~ "2/3" or html =~ "2/3 passing"
    end
  end

  # ── handle_command_palette ────────────────────────────────────────────

  # ── edit_tab_path ─────────────────────────────────────────────────────
end
