defmodule Blackboex.AuditTest do
  use Blackboex.DataCase, async: true

  alias Blackboex.Accounts
  alias Blackboex.Apis
  alias Blackboex.Apis.Keys
  alias Blackboex.Audit
  alias Blackboex.Audit.AuditLog
  alias Blackboex.Files
  alias Blackboex.Flows
  alias Blackboex.FlowSchedules
  alias Blackboex.Interfaces
  alias Blackboex.Organizations
  alias Blackboex.ProjectEnvVars
  alias Blackboex.Projects
  alias Blackboex.Repo

  @moduletag :unit

  setup do
    {user, org} = user_and_org_fixture()
    Audit.track(user_id: user.id, ip_address: "203.0.113.7")
    %{user: user, org: org, project: project_fixture(%{org: org, user: user})}
  end

  defp actions(org, filters \\ %{}), do: org.id |> Audit.list(filters) |> Enum.map(& &1.action)
  defp newest(org), do: org.id |> Audit.list() |> hd()

  defp at(log, time),
    do: Repo.update_all(where(AuditLog, id: ^log.id), set: [inserted_at: time])

  describe "record/3" do
    test "says who did it, from where, and what it was", context do
      %{org: org, project: project, user: user} = context
      flow = flow_fixture(%{org: org, project: project, user: user, name: "Orders"})
      {:ok, _flow} = Flows.delete_flow(flow)

      assert %{action: "flow.deleted", name: "Orders", ip_address: "203.0.113.7"} =
               log = newest(org)

      assert {log.user.id, log.project.id, log.thing_id} == {user.id, project.id, flow.id}
    end

    test "gives back what it got, and an error records nothing", %{org: org, project: project} do
      assert Audit.record({:error, :no}, "project.deleted") == {:error, :no}
      assert Audit.record({:ok, project}, "project.updated") == {:ok, project}
      assert Audit.record(project, "project.updated") == project
      assert Enum.count(actions(org), &(&1 == "project.updated")) == 2
    end

    test "goes away with its transaction", %{org: org, project: project} do
      Repo.transaction(fn ->
        Audit.record(project, "project.deleted")
        Repo.rollback(:changed_my_mind)
      end)

      refute "project.deleted" in actions(org)
    end

    test "an action that nobody described is a mistake", %{project: project} do
      assert_raise KeyError, fn -> Audit.record(project, "project.painted") end
    end

    test "what the server makes by itself is not there", %{org: org, project: project} do
      result = Audit.without(fn -> Audit.record(project, "project.deleted") end)
      assert result == project
      refute "project.deleted" in actions(org)

      Audit.record(project, "project.deleted")
      assert newest(org).user_id == context_user(org)
    end

    test "without a person, the server did it", %{org: org, project: project} do
      Audit.track(user_id: nil, ip_address: nil)
      Audit.record(project, "project.updated")
      assert Audit.person(newest(org)) == "The server"
      assert [_one] = Audit.list(org.id, %{user_id: :server})
    end

    test "without a user but with an address, it was a person", %{org: org, project: project} do
      Audit.track(user_id: nil, ip_address: "10.0.0.9")
      Audit.record(project, "project.deleted")
      assert Audit.person(newest(org)) == "Someone without an account"
      assert Audit.list(org.id, %{user_id: :server}) == []
    end
  end

  defp context_user(org), do: org |> Organizations.list_memberships() |> hd() |> Map.get(:user_id)

  describe "what is recorded" do
    test "people", %{org: org} do
      other = user_fixture()
      {:ok, membership} = Organizations.add_member(org, other, :member)
      {:ok, membership} = Organizations.update_member_role(membership, :admin)
      {:ok, _membership} = Organizations.remove_member(org, membership)

      assert [removed, changed, joined | _before] = Audit.list(org.id)

      assert {joined.action, joined.user_id, joined.name} ==
               {"member.joined", other.id, other.email}

      assert {changed.action, changed.detail} == {"member.role_changed", "member → admin"}
      assert {removed.action, removed.name} == {"member.removed", other.email}
    end

    test "invitations", %{org: org, user: user} do
      {:ok, %{raw_token: token}} =
        Organizations.invite_member(org, user, %{email: "new@example.com", role: :admin})

      assert %{action: "member.invited", name: "new@example.com", detail: "admin"} = newest(org)

      {:ok, %{user: new}} = Organizations.accept_invitation(token, %{password: "a long password"})
      assert %{action: "member.joined"} = joined = newest(org)
      assert joined.user_id == new.id
    end

    test "the access to a project", %{org: org, project: project} do
      member = org_member_fixture(%{org: org}) |> Repo.preload(:user)
      {:ok, membership} = Projects.add_project_member(project, member.user, :viewer)
      {:ok, membership} = Projects.update_project_member_role(membership, :editor)
      {:ok, _membership} = Projects.remove_project_member(membership)

      assert [%{action: "project_member.removed"}, changed, added | _before] = Audit.list(org.id)
      assert {added.action, added.name} == {"project_member.added", member.user.email}
      assert {changed.detail, changed.project_id} == {"viewer → editor", project.id}
    end

    test "settings, only when something changed", %{org: org, project: project} do
      {:ok, _project} = Projects.update_project(project, %{history_days: 30, name: "Sales"})
      assert %{action: "project.updated", name: "Sales"} = log = newest(org)
      assert log.detail =~ "for how long the history stays"
      assert log.detail =~ "name"

      {:ok, org} = Organizations.update_organization(org, %{activity_days: 90})

      assert %{action: "organization.updated", detail: "for how long the activity stays"} =
               newest(org)

      {:ok, _org} = Organizations.update_organization(org, %{activity_days: 90})
      assert Enum.count(actions(org), &(&1 == "organization.updated")) == 1
    end

    test "keys, with their API and never with the key", %{org: org, project: project, user: user} do
      api = api_fixture(%{org: org, project: project, user: user, name: "Prices"})
      {:ok, plain, key} = Keys.create_key(api, %{label: "Site", organization_id: org.id})
      {:ok, _plain, _key} = Keys.rotate_key(key)

      assert [created, revoked, first | _before] = Audit.list(org.id)
      assert {first.action, first.name, first.detail} == {"api_key.created", "Site", "Prices"}
      assert {revoked.action, created.action} == {"api_key.revoked", "api_key.created"}
      refute inspect([created, revoked, first]) =~ plain
    end

    test "env vars, never with the value", %{org: org, project: project} do
      env_var =
        project_env_var_fixture(%{
          organization_id: org.id,
          project_id: project.id,
          name: "TOKEN",
          value: "s3cr3t-value"
        })

      {:ok, env_var} = ProjectEnvVars.update(env_var, %{value: "s3cr3t-again"})
      {:ok, _env_var} = ProjectEnvVars.delete(env_var)

      assert [%{action: "env_var.deleted"}, updated, created | _before] = Audit.list(org.id)
      assert updated.action == "env_var.updated"
      assert {created.action, created.name} == {"env_var.created", "TOKEN"}
      refute inspect([updated, created]) =~ "s3cr3t"
    end

    test "who can call an API", %{org: org, project: project, user: user} do
      api = api_fixture(%{org: org, project: project, user: user, requires_auth: true})
      {:ok, api} = Apis.update_api(api, %{requires_auth: false})
      assert %{action: "api.access_changed", detail: "anyone"} = newest(org)

      {:ok, api} = Apis.update_api(api, %{description: "Other"})
      assert Enum.count(actions(org), &(&1 == "api.access_changed")) == 1

      {:ok, _api} = Apis.delete_api(api)
      assert %{action: "api.deleted"} = newest(org)
    end

    test "forms and chats", %{project: project, org: org, user: user} do
      form = form_fixture(%{project: project, org: org, user: user, title: "Contact"})
      {:ok, form} = Interfaces.publish(form)
      {:ok, form} = Interfaces.update(form, %{sites: ["example.com"]})
      {:ok, form} = Interfaces.unpublish(form)
      {:ok, _form} = Interfaces.delete(form)

      assert ["form.deleted", "form.unpublished", "form.access_changed", "form.published" | _] =
               actions(org)

      assert %{name: "Contact", detail: "anyone, and inside https://example.com"} =
               Enum.find(Audit.list(org.id), &(&1.action == "form.access_changed"))
    end

    test "files that people share, and not the ones of a flow", %{org: org, project: project} do
      file = file_fixture(%{project: project, name: "report.pdf"})
      {_file, _address} = Files.open_link(file, 7)
      refute "file.shared" in actions(org)

      {file, _address} = Files.share(file, 7)
      file |> Files.stop_sharing() |> Files.stop_sharing()

      assert ["file.unshared", "file.shared" | _before] = actions(org)
      assert Enum.at(Audit.list(org.id), 1).detail == "for 7 days"
    end

    test "schedules", %{org: org, project: project, user: user} do
      flow = flow_fixture(%{org: org, project: project, user: user})
      schedule = flow_schedule_fixture(%{flow: flow})
      {:ok, schedule} = FlowSchedules.update(schedule, %{enabled: false})
      {:ok, schedule} = FlowSchedules.update(schedule, %{enabled: true})
      {:ok, _schedule} = FlowSchedules.delete(schedule)

      assert ["schedule.deleted", "schedule.resumed", "schedule.paused" | _before] = actions(org)
    end
  end

  test "every action in the code has its words" do
    known = Enum.flat_map(Audit.groups(), &Audit.Actions.of/1)
    files = Path.wildcard(Path.expand("../../lib/**/*.ex", __DIR__))

    used =
      for file <- files,
          [_all, action] <-
            Regex.scan(~r/Audit\.record\([^)]*?"([a-z_]+\.[a-z_]+)"/, File.read!(file)),
          do: action

    assert length(used) > 30
    assert used -- known == []
    assert known == Enum.uniq(known)
  end

  describe "what an organization sees" do
    test "the logins of its people, since they joined", %{org: org} do
      member = user_fixture()
      old = login(member)
      at(old, DateTime.add(DateTime.utc_now(), -1, :day))
      {:ok, membership} = Organizations.add_member(org, member, :member)
      login(member)
      login(user_fixture())

      assert [%{user_id: user_id}] = Audit.list(org.id, %{group: :login})
      assert user_id == member.id

      # Who left takes their logins, and leaves what they did here
      {:ok, _membership} = Organizations.remove_member(org, membership)
      assert Audit.list(org.id, %{group: :login}) == []
      assert "member.joined" in actions(org)
    end

    test "nothing of another organization", %{org: org} do
      {user, other} = user_and_org_fixture()
      Audit.record(project_fixture(%{org: other, user: user}), "project.updated")

      refute "project.updated" in actions(org)
      assert "project.updated" in actions(other)
    end
  end

  defp login(user) do
    Audit.record(user, "login.done", by: user)

    Repo.one!(
      from l in AuditLog,
        where: l.user_id == ^user.id and l.action == "login.done",
        order_by: [desc: l.inserted_at],
        limit: 1
    )
  end

  describe "filters" do
    setup %{org: org, project: project} do
      other = user_fixture()
      {:ok, _membership} = Organizations.add_member(org, other, :member)
      Audit.record(project, "project.updated", by: other)
      Audit.track(user_id: nil, ip_address: nil)
      Audit.record(project, "project.deleted")
      %{other: other}
    end

    test "by person", %{org: org, other: other} do
      assert ["project.updated", "member.joined"] = actions(org, %{user_id: other.id})
      assert ["project.deleted"] = actions(org, %{user_id: :server})
      assert other.id in Enum.map(Audit.people(org.id), & &1.id)
    end

    test "by kind, with how many each one has", %{org: org, other: other} do
      assert actions(org, %{group: :gone}) == ["project.deleted"]
      assert %{gone: 1, people: 1, secrets: 0} = Audit.counts(org.id, %{group: :gone})
      assert %{all: 2, gone: 0} = Audit.counts(org.id, %{user_id: other.id})
    end

    test "by period", %{org: org} do
      at(newest(org), DateTime.add(DateTime.utc_now(), -8, :day))
      assert actions(org, %{group: :gone, days: 7}) == []
      assert actions(org, %{group: :gone, days: 30}) == ["project.deleted"]
    end
  end

  test "a file with everything, that no spreadsheet runs", %{org: org, project: project} do
    {:ok, _project} = Projects.update_project(project, %{name: "=1+1"})

    assert [header, line | _more] =
             org.id
             |> Audit.export_csv(%{}, "", &(&2 <> IO.iodata_to_binary(&1)))
             |> String.split("\r\n")

    assert header == "time,person,action,name,detail,project,ip_address"
    assert line =~ ",changed the settings of the project,'=1+1,name,'=1+1,203.0.113.7"
  end

  describe "prune/0" do
    test "each organization says for how long", %{org: org, project: project} do
      Audit.record(project, "project.updated")
      at(newest(org), DateTime.add(DateTime.utc_now(), -100, :day))
      Audit.prune()
      assert "project.updated" in actions(org)

      {:ok, org} = Organizations.update_organization(org, %{activity_days: 90})
      Audit.prune()
      refute "project.updated" in actions(org)

      {:ok, org} = Organizations.update_organization(org, %{activity_days: nil})
      at(newest(org), DateTime.add(DateTime.utc_now(), -5000, :day))
      Audit.prune()
      assert "organization.updated" in actions(org)
    end

    test "logins stay for a year", %{user: user} do
      user |> login() |> at(DateTime.add(DateTime.utc_now(), -364, :day))
      user |> login() |> at(DateTime.add(DateTime.utc_now(), -366, :day))
      Audit.prune()
      assert Repo.aggregate(where(AuditLog, user_id: ^user.id, action: "login.done"), :count) == 1
    end
  end

  test "logins and invitations that expired are deleted", %{user: user, org: org} do
    token = Accounts.generate_user_session_token(user)
    old = Accounts.generate_user_session_token(user)

    Repo.update_all(where(Accounts.UserToken, token: ^old),
      set: [inserted_at: DateTime.add(DateTime.utc_now(), -15, :day)]
    )

    attrs = %{organization_id: org.id, invited_by_id: user.id}
    %{invitation: good} = org_invitation_fixture(attrs)
    two_days_ago = DateTime.add(DateTime.utc_now(), -2, :day)
    org_invitation_fixture(Map.put(attrs, :expires_at, two_days_ago))

    Accounts.delete_old_tokens()
    Organizations.delete_old_invitations()

    assert {%{}, _time} = Accounts.get_user_by_session_token(token)
    assert Repo.all(from t in Accounts.UserToken, where: t.token == ^old) == []
    assert [%{id: id}] = Repo.all(where(Organizations.Invitation, organization_id: ^org.id))
    assert id == good.id
  end
end
