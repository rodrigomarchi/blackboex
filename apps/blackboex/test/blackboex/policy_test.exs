defmodule Blackboex.PolicyTest do
  use Blackboex.DataCase, async: true

  alias Blackboex.Accounts.Scope
  alias Blackboex.Organizations
  alias Blackboex.Policy
  alias Blackboex.Projects

  @moduletag :unit

  defp scope_with_role(role) do
    owner = user_fixture()

    {:ok, %{organization: org, membership: membership}} =
      Organizations.create_organization(owner, %{name: "test org #{abs(System.unique_integer())}"})

    user =
      if role == :owner do
        owner
      else
        member = user_fixture()
        {:ok, _} = Organizations.add_member(org, member, role)
        member
      end

    membership =
      if role == :owner do
        membership
      else
        Organizations.get_user_membership(org, user)
      end

    scope =
      user
      |> Scope.for_user()
      |> Scope.with_organization(org, membership)

    {scope, org}
  end

  describe "owner permissions" do
    test "owner can manage any resource in their org" do
      {scope, org} = scope_with_role(:owner)

      assert Policy.authorize?(:organization_create, scope, org)
      assert Policy.authorize?(:organization_read, scope, org)
      assert Policy.authorize?(:organization_update, scope, org)
      assert Policy.authorize?(:organization_delete, scope, org)
      assert Policy.authorize?(:membership_create, scope, org)
      assert Policy.authorize?(:membership_read, scope, org)
      assert Policy.authorize?(:membership_update, scope, org)
      assert Policy.authorize?(:membership_delete, scope, org)
    end
  end

  describe "admin permissions" do
    test "admin can manage the organization but not its members" do
      {scope, org} = scope_with_role(:admin)

      assert Policy.authorize?(:organization_read, scope, org)
      assert Policy.authorize?(:organization_create, scope, org)
      assert Policy.authorize?(:organization_update, scope, org)
      assert Policy.authorize?(:organization_delete, scope, org)
      refute Policy.authorize?(:membership_create, scope, org)
      assert Policy.authorize?(:membership_read, scope, org)
      refute Policy.authorize?(:membership_update, scope, org)
      refute Policy.authorize?(:membership_delete, scope, org)
    end
  end

  describe "member permissions" do
    test "member can read organization" do
      {scope, org} = scope_with_role(:member)

      assert Policy.authorize?(:organization_read, scope, org)
    end

    test "member can read membership" do
      {scope, org} = scope_with_role(:member)

      assert Policy.authorize?(:membership_read, scope, org)
    end

    test "member cannot create, update, or delete organization" do
      {scope, org} = scope_with_role(:member)

      refute Policy.authorize?(:organization_create, scope, org)
      refute Policy.authorize?(:organization_update, scope, org)
      refute Policy.authorize?(:organization_delete, scope, org)
    end

    test "member cannot create, update, or delete membership" do
      {scope, org} = scope_with_role(:member)

      refute Policy.authorize?(:membership_create, scope, org)
      refute Policy.authorize?(:membership_update, scope, org)
      refute Policy.authorize?(:membership_delete, scope, org)
    end
  end

  describe "api_key permissions" do
    test "owner can create, revoke, and rotate api keys" do
      {scope, org} = scope_with_role(:owner)

      assert Policy.authorize?(:api_key_create, scope, org)
      assert Policy.authorize?(:api_key_revoke, scope, org)
      assert Policy.authorize?(:api_key_rotate, scope, org)
    end

    test "admin can create, revoke, and rotate api keys" do
      {scope, org} = scope_with_role(:admin)

      assert Policy.authorize?(:api_key_create, scope, org)
      assert Policy.authorize?(:api_key_revoke, scope, org)
      assert Policy.authorize?(:api_key_rotate, scope, org)
    end

    test "member cannot create, revoke, or rotate api keys" do
      {scope, org} = scope_with_role(:member)

      refute Policy.authorize?(:api_key_create, scope, org)
      refute Policy.authorize?(:api_key_revoke, scope, org)
      refute Policy.authorize?(:api_key_rotate, scope, org)
    end
  end

  describe "api permissions" do
    test "owner can do all api actions" do
      {scope, org} = scope_with_role(:owner)

      for action <- [
            :api_create,
            :api_read,
            :api_update,
            :api_delete,
            :api_publish,
            :api_unpublish,
            :api_generate_tests,
            :api_run_tests,
            :api_generate_docs
          ] do
        assert Policy.authorize?(action, scope, org),
               "Owner should be allowed #{action}"
      end
    end

    test "admin can do all api actions" do
      {scope, org} = scope_with_role(:admin)

      for action <- [
            :api_create,
            :api_read,
            :api_update,
            :api_delete,
            :api_publish,
            :api_unpublish,
            :api_generate_tests,
            :api_run_tests,
            :api_generate_docs
          ] do
        assert Policy.authorize?(action, scope, org),
               "Admin should be allowed #{action}"
      end
    end

    test "editor can create, read, update, generate_tests, run_tests, generate_docs" do
      {scope, org, _project} = scope_with_project_role(:editor)

      for action <- [
            :api_create,
            :api_read,
            :api_update,
            :api_generate_tests,
            :api_run_tests,
            :api_generate_docs
          ] do
        assert Policy.authorize?(action, scope, org),
               "Editor should be allowed #{action}"
      end
    end

    test "a member of the organization without a project can do nothing with its APIs" do
      {scope, org} = scope_with_role(:member)

      for action <- [:api_create, :api_read, :api_update, :api_delete, :flow_read, :page_read],
          do: refute(Policy.authorize?(action, scope, org))
    end

    test "editor cannot delete, publish, or unpublish APIs" do
      {scope, org, _project} = scope_with_project_role(:editor)

      refute Policy.authorize?(:api_delete, scope, org)
      refute Policy.authorize?(:api_publish, scope, org)
      refute Policy.authorize?(:api_unpublish, scope, org)
    end
  end

  describe "authorize_and_track/3" do
    test "returns :ok for authorized action" do
      {scope, org} = scope_with_role(:owner)

      assert :ok = Policy.authorize_and_track(:organization_read, scope, org)
    end

    test "returns {:error, :unauthorized} for denied action" do
      {scope, org} = scope_with_role(:member)

      assert {:error, :unauthorized} =
               Policy.authorize_and_track(:organization_delete, scope, org)
    end

    test "emits telemetry on denied action" do
      {scope, org} = scope_with_role(:member)

      # Attach a telemetry handler to verify emission
      ref = make_ref()
      handler_id = "test-policy-denied-#{inspect(ref)}"
      test_pid = self()

      :telemetry.attach(
        handler_id,
        [:blackboex, :policy, :denied],
        fn _event, _measurements, metadata, _config ->
          if metadata.action == :organization_delete do
            send(test_pid, {:telemetry_fired, metadata})
          end
        end,
        nil
      )

      on_exit(fn -> :telemetry.detach(handler_id) end)

      Policy.authorize_and_track(:organization_delete, scope, org)

      assert_receive {:telemetry_fired, metadata}
      assert metadata.action == :organization_delete
    end

    test "does not emit telemetry on allowed action" do
      {scope, org} = scope_with_role(:owner)

      ref = make_ref()
      handler_id = "test-policy-allowed-#{inspect(ref)}"
      test_pid = self()

      :telemetry.attach(
        handler_id,
        [:blackboex, :policy, :denied],
        fn _event, _measurements, metadata, _config ->
          if metadata.action == :organization_read do
            send(test_pid, {:telemetry_fired, metadata})
          end
        end,
        nil
      )

      on_exit(fn -> :telemetry.detach(handler_id) end)

      Policy.authorize_and_track(:organization_read, scope, org)

      refute_receive {:telemetry_fired, _}, 100
    end
  end

  describe "cross-org access" do
    test "user cannot access resources from another org" do
      {scope, _org} = scope_with_role(:owner)
      other_user = user_fixture()

      {:ok, %{organization: other_org}} =
        Organizations.create_organization(other_user, %{name: "Other Org"})

      refute Policy.authorize?(:organization_read, scope, other_org)
      refute Policy.authorize?(:organization_update, scope, other_org)
    end

    test "user cannot access APIs from another org" do
      {scope, _org} = scope_with_role(:owner)
      other_user = user_fixture()

      {:ok, %{organization: other_org}} =
        Organizations.create_organization(other_user, %{name: "Other Org 2"})

      refute Policy.authorize?(:api_read, scope, other_org)
      refute Policy.authorize?(:api_create, scope, other_org)
      refute Policy.authorize?(:api_delete, scope, other_org)
    end

    test "user cannot manage api_keys from another org" do
      {scope, _org} = scope_with_role(:owner)
      other_user = user_fixture()

      {:ok, %{organization: other_org}} =
        Organizations.create_organization(other_user, %{name: "Other Org 3"})

      refute Policy.authorize?(:api_key_create, scope, other_org)
      refute Policy.authorize?(:api_key_revoke, scope, other_org)
    end
  end

  # ---------------------------------------------------------------------------
  # Project hierarchy permissions (Fase 3)
  # ---------------------------------------------------------------------------

  defp scope_with_org_role(org_role) do
    owner = user_fixture()

    {:ok, %{organization: org}} =
      Organizations.create_organization(owner, %{
        name: "proj org #{abs(System.unique_integer())}"
      })

    {user, membership} =
      if org_role == :owner do
        {owner, Organizations.get_user_membership(org, owner)}
      else
        member = user_fixture()
        {:ok, _} = Organizations.add_member(org, member, org_role)
        {member, Organizations.get_user_membership(org, member)}
      end

    project = Projects.get_default_project(org.id)

    scope =
      user
      |> Scope.for_user()
      |> Scope.with_organization(org, membership)
      |> Scope.with_project(project, nil)

    {scope, org, project}
  end

  defp scope_with_project_role(project_role) do
    owner = user_fixture()

    {:ok, %{organization: org}} =
      Organizations.create_organization(owner, %{
        name: "proj org #{abs(System.unique_integer())}"
      })

    project = Projects.get_default_project(org.id)
    member = user_fixture()
    {:ok, _} = Organizations.add_member(org, member, :member)
    member_org_membership = Organizations.get_user_membership(org, member)
    {:ok, project_membership} = Projects.add_project_member(project, member, project_role)

    scope =
      member
      |> Scope.for_user()
      |> Scope.with_organization(org, member_org_membership)
      |> Scope.with_project(project, project_membership)

    {scope, org, project}
  end

  describe "project creation permissions" do
    test "org owner can create project" do
      {scope, org, _project} = scope_with_org_role(:owner)
      assert Policy.authorize?(:project_create, scope, org)
    end

    test "org admin can create project" do
      {scope, org, _project} = scope_with_org_role(:admin)
      assert Policy.authorize?(:project_create, scope, org)
    end

    test "org member can create project" do
      {scope, org, _project} = scope_with_org_role(:member)
      assert Policy.authorize?(:project_create, scope, org)
    end
  end

  describe "api permissions via project roles" do
    test "project viewer cannot create api" do
      {scope, org, _project} = scope_with_project_role(:viewer)
      refute Policy.authorize?(:api_create, scope, org)
    end

    test "project editor can create api" do
      {scope, org, _project} = scope_with_project_role(:editor)
      assert Policy.authorize?(:api_create, scope, org)
    end

    test "project editor cannot delete api" do
      {scope, org, _project} = scope_with_project_role(:editor)
      refute Policy.authorize?(:api_delete, scope, org)
    end

    test "project admin can delete api" do
      {scope, org, _project} = scope_with_project_role(:admin)
      assert Policy.authorize?(:api_delete, scope, org)
    end

    test "org owner can do everything in project without explicit membership" do
      {scope, org, _project} = scope_with_org_role(:owner)
      assert Policy.authorize?(:api_create, scope, org)
      assert Policy.authorize?(:api_read, scope, org)
      assert Policy.authorize?(:api_update, scope, org)
      assert Policy.authorize?(:api_delete, scope, org)
    end

    test "org admin can do everything in project without explicit membership" do
      {scope, org, _project} = scope_with_org_role(:admin)
      assert Policy.authorize?(:api_create, scope, org)
      assert Policy.authorize?(:api_read, scope, org)
      assert Policy.authorize?(:api_update, scope, org)
      assert Policy.authorize?(:api_delete, scope, org)
    end
  end

  describe "the AI agent of flows" do
    test "is for who edits the project" do
      for {role, allowed} <- [admin: true, editor: true, viewer: false] do
        {scope, org, _project} = scope_with_project_role(role)
        assert Policy.authorize?(:flow_agent_use, scope, org) == allowed
      end
    end
  end

  describe "project membership management permissions" do
    test "project admin can add project members" do
      {scope, org, _project} = scope_with_project_role(:admin)
      assert Policy.authorize?(:project_membership_create, scope, org)
    end

    test "project editor cannot add members" do
      {scope, org, _project} = scope_with_project_role(:editor)
      refute Policy.authorize?(:project_membership_create, scope, org)
    end

    test "project viewer cannot update project" do
      {scope, org, _project} = scope_with_project_role(:viewer)
      refute Policy.authorize?(:project_update, scope, org)
    end
  end
end
