defmodule Blackboex.Tenancy.CompositeTenantFkTest do
  @moduledoc """
  Locks the tenancy invariant (plano §2.4 / §5.3): a resource's
  `organization_id` MUST equal its project's `organization_id`, enforced at the
  DB level by a composite foreign key
  `(project_id, organization_id) → projects(id, organization_id)`.

  This is the backstop for inserts that bypass the `Apis` facade's
  `ensure_project_in_org/2` app guard (`bin/blackboex eval`, future
  code paths). The mismatch case is built directly with `Api.changeset/2` +
  `Repo.insert/1` because no fixture produces an intentionally tenant-incoherent
  row — it is the DB constraint itself under test.
  """
  use Blackboex.DataCase, async: true

  alias Blackboex.Apis
  alias Blackboex.Apis.Api
  alias Blackboex.Flows.Flow
  alias Blackboex.Pages.Page
  alias Blackboex.Playgrounds.Playground
  alias Blackboex.Projects
  alias Blackboex.Repo
  alias Blackboex.Tables

  describe "apis composite tenant FK" do
    setup [:create_user_and_org]

    test "rejects an api whose organization_id differs from its project's org",
         %{user: user, org: org_a} do
      project_a = project_fixture(%{user: user, org: org_a})
      org_b = org_fixture(%{user: user})

      changeset =
        Api.changeset(%Api{}, %{
          name: "Mismatch API",
          slug: "mismatch-#{System.unique_integer([:positive])}",
          template_type: "computation",
          project_id: project_a.id,
          organization_id: org_b.id,
          user_id: user.id
        })

      assert {:error, changeset} = Repo.insert(changeset)
      assert errors_on(changeset)[:project_id] not in [nil, []]
    end

    test "accepts an api whose organization_id matches its project's org", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})
      project = Projects.get_project(org.id, api.project_id)

      assert api.organization_id == project.organization_id
    end
  end

  describe "move_api/2 under the composite FK" do
    setup [:create_user_and_org]

    test "moving an api to another project in the same org still succeeds",
         %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})
      other_project = project_fixture(%{user: user, org: org})

      assert {:ok, moved} = Apis.move_api(api, other_project.id)
      assert moved.project_id == other_project.id
      assert moved.organization_id == org.id
    end
  end

  describe "flows composite tenant FK" do
    setup [:create_user_and_org]

    test "rejects a flow whose organization_id differs from its project's org",
         %{user: user, org: org_a} do
      project_a = project_fixture(%{user: user, org: org_a})
      org_b = org_fixture(%{user: user})

      changeset =
        Flow.changeset(%Flow{}, %{
          name: "Mismatch Flow",
          project_id: project_a.id,
          organization_id: org_b.id,
          user_id: user.id
        })

      assert {:error, changeset} = Repo.insert(changeset)
      assert errors_on(changeset)[:project_id] not in [nil, []]
    end
  end

  describe "pages composite tenant FK" do
    setup [:create_user_and_org]

    test "rejects a page whose organization_id differs from its project's org",
         %{user: user, org: org_a} do
      project_a = project_fixture(%{user: user, org: org_a})
      org_b = org_fixture(%{user: user})

      changeset =
        Page.changeset(%Page{}, %{
          title: "Mismatch Page",
          project_id: project_a.id,
          organization_id: org_b.id,
          user_id: user.id
        })

      assert {:error, changeset} = Repo.insert(changeset)
      assert errors_on(changeset)[:project_id] not in [nil, []]
    end
  end

  describe "playgrounds composite tenant FK" do
    setup [:create_user_and_org]

    test "rejects a playground whose organization_id differs from its project's org",
         %{user: user, org: org_a} do
      project_a = project_fixture(%{user: user, org: org_a})
      org_b = org_fixture(%{user: user})

      changeset =
        Playground.changeset(%Playground{}, %{
          name: "Mismatch Playground",
          project_id: project_a.id,
          organization_id: org_b.id,
          user_id: user.id
        })

      assert {:error, changeset} = Repo.insert(changeset)
      assert errors_on(changeset)[:project_id] not in [nil, []]
    end
  end

  describe "tables composite tenant FK" do
    setup [:create_user_and_org]

    test "rejects a table whose organization_id differs from its project's org",
         %{user: user, org: org_a} do
      project_a = project_fixture(%{user: user, org: org_a})
      org_b = org_fixture(%{user: user})
      mismatch = %{project_a | organization_id: org_b.id}

      assert {:error, changeset} =
               Tables.create(mismatch, %{name: "Mismatch", columns: [%{name: "a"}]})

      assert errors_on(changeset)[:project_id] not in [nil, []]
    end
  end
end
