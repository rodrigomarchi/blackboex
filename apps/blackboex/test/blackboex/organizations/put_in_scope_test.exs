defmodule Blackboex.Organizations.PutInScopeTest do
  use Blackboex.DataCase, async: true

  @moduletag :integration

  alias Blackboex.Accounts.Scope
  alias Blackboex.Organizations

  setup :create_user_and_org

  test "uses the organization when the user is a member", %{user: user, org: org} do
    scope = Organizations.put_in_scope(Scope.for_user(user), org.id)

    assert scope.organization.id == org.id
    assert scope.membership.user_id == user.id
  end

  test "uses the first organization of the user instead of one from others", %{user: user} do
    {_other_user, other_org} = user_and_org_fixture()
    first = hd(Organizations.list_user_organizations(user))

    assert Organizations.put_in_scope(Scope.for_user(user), other_org.id).organization.id ==
             first.id

    assert Organizations.put_in_scope(Scope.for_user(user), nil).organization.id == first.id
  end

  test "without a user there is nothing to add" do
    assert Organizations.put_in_scope(nil, Ecto.UUID.generate()) == nil
  end
end
