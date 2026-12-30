defmodule Blackboex.TenancyTest do
  @moduledoc """
  Unit tests for the `Blackboex.Tenancy` scoping helpers (plano §2.4). They
  replace the repeated `where(... organization_id == ^id ...)` /
  `where(... project_id == ^id ...)` boilerplate across the `*Queries` modules
  and refuse to build an unscoped query from a tenant-less `%Scope{}`.
  """
  use Blackboex.DataCase, async: true

  alias Blackboex.Accounts.Scope
  alias Blackboex.Apis.Api
  alias Blackboex.Tenancy

  setup [:create_user_and_org]

  describe "scope_org/2" do
    test "filters by organization_id from a raw id", %{user: user, org: org} do
      mine = api_fixture(%{user: user, org: org})
      other = api_fixture()

      ids = Api |> Tenancy.scope_org(org.id) |> Repo.all() |> Enum.map(& &1.id)

      assert mine.id in ids
      refute other.id in ids
    end

    test "filters by organization from a %Scope{}", %{user: user, org: org} do
      mine = api_fixture(%{user: user, org: org})
      other = api_fixture()

      scope = %Scope{organization: org}
      ids = Api |> Tenancy.scope_org(scope) |> Repo.all() |> Enum.map(& &1.id)

      assert mine.id in ids
      refute other.id in ids
    end

    test "raises on a %Scope{} without an organization" do
      assert_raise ArgumentError, fn -> Tenancy.scope_org(Api, %Scope{}) end
    end
  end

  describe "scope_project/2" do
    test "filters by project_id from a raw id", %{user: user, org: org} do
      mine = api_fixture(%{user: user, org: org})

      other =
        api_fixture(%{user: user, org: org, project: project_fixture(%{user: user, org: org})})

      ids = Api |> Tenancy.scope_project(mine.project_id) |> Repo.all() |> Enum.map(& &1.id)

      assert mine.id in ids
      refute other.id in ids
    end

    test "filters by project from a %Scope{}", %{user: user, org: org} do
      project = project_fixture(%{user: user, org: org})
      mine = api_fixture(%{user: user, org: org, project: project})

      other =
        api_fixture(%{user: user, org: org, project: project_fixture(%{user: user, org: org})})

      scope = %Scope{project: project}
      ids = Api |> Tenancy.scope_project(scope) |> Repo.all() |> Enum.map(& &1.id)

      assert mine.id in ids
      refute other.id in ids
    end

    test "raises on a %Scope{} without a project" do
      assert_raise ArgumentError, fn -> Tenancy.scope_project(Api, %Scope{}) end
    end
  end
end
