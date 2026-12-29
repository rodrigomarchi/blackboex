defmodule Blackboex.Projects.EnsureInOrgTest do
  use Blackboex.DataCase, async: true

  @moduletag :integration

  alias Blackboex.Projects

  setup :create_user_and_org

  test "accepts only a project of the organization", %{org: org, project: project} do
    {_other_user, other_org} = user_and_org_fixture()

    assert Projects.ensure_in_org(project.id, org.id) == :ok
    assert Projects.ensure_in_org(project.id, other_org.id) == {:error, :forbidden}
    assert Projects.ensure_in_org(Ecto.UUID.generate(), org.id) == {:error, :forbidden}
  end

  test "leaves missing ids to the changeset", %{org: org, project: project} do
    assert Projects.ensure_in_org(nil, org.id) == :ok
    assert Projects.ensure_in_org(project.id, nil) == :ok
  end
end
