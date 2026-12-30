defmodule Blackboex.Projects.ProjectQueriesTest do
  use Blackboex.DataCase, async: true

  alias Blackboex.Projects.ProjectQueries
  alias Blackboex.Repo

  describe "by_org_and_slug/2" do
    test "returns the correct project" do
      user = user_fixture()
      org = org_fixture(%{user: user})

      {:ok, %{project: project}} =
        Blackboex.Projects.create_project(org, user, %{name: "Slug Test"})

      result = Repo.one(ProjectQueries.by_org_and_slug(org.id, project.slug))
      assert result.id == project.id
    end

    test "returns nil for nonexistent slug" do
      org = org_fixture()
      result = Repo.one(ProjectQueries.by_org_and_slug(org.id, "nonexistent-abc123"))
      assert result == nil
    end
  end

  describe "for_user/2" do
    test "leaves out the projects of other organizations" do
      user = user_fixture()
      org1 = org_fixture(%{user: user})
      org2 = org_fixture(%{user: user})

      {:ok, %{project: p1}} = Blackboex.Projects.create_project(org1, user, %{name: "Proj Org1"})
      {:ok, %{project: _p2}} = Blackboex.Projects.create_project(org2, user, %{name: "Proj Org2"})

      results = Repo.all(ProjectQueries.for_user(org1.id, user.id))
      assert Enum.any?(results, &(&1.id == p1.id))
      refute Enum.any?(results, &(&1.organization_id != org1.id))
    end

    test "returns projects where user is member" do
      owner = user_fixture()
      org = org_fixture(%{user: owner})
      member = user_fixture()
      Blackboex.Organizations.add_member(org, member, :member)

      {:ok, %{project: project}} = Blackboex.Projects.create_project(org, owner, %{name: "Proj"})
      Blackboex.Projects.add_project_member(project, member, :viewer)

      results = Repo.all(ProjectQueries.for_user(org.id, member.id))
      assert Enum.any?(results, &(&1.id == project.id))
    end

    test "returns all projects when user is org owner" do
      user = user_fixture()
      org = org_fixture(%{user: user})
      {:ok, %{project: project}} = Blackboex.Projects.create_project(org, user, %{name: "Proj"})

      results = Repo.all(ProjectQueries.for_user(org.id, user.id))
      assert Enum.any?(results, &(&1.id == project.id))
    end

    test "returns all projects when user is org admin" do
      owner = user_fixture()
      org = org_fixture(%{user: owner})
      admin = user_fixture()
      Blackboex.Organizations.add_member(org, admin, :admin)
      {:ok, %{project: project}} = Blackboex.Projects.create_project(org, owner, %{name: "Proj"})

      results = Repo.all(ProjectQueries.for_user(org.id, admin.id))
      assert Enum.any?(results, &(&1.id == project.id))
    end

    test "does not return projects for org member without project membership" do
      owner = user_fixture()
      org = org_fixture(%{user: owner})
      member = user_fixture()
      Blackboex.Organizations.add_member(org, member, :member)

      {:ok, %{project: project}} = Blackboex.Projects.create_project(org, owner, %{name: "Proj"})

      results = Repo.all(ProjectQueries.for_user(org.id, member.id))
      refute Enum.any?(results, &(&1.id == project.id))
    end
  end
end
