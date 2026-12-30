defmodule Blackboex.TwoStepsTest do
  use Blackboex.DataCase, async: true

  @moduletag :integration

  alias Blackboex.Audit
  alias Blackboex.Projects
  alias Blackboex.Repo
  alias Blackboex.TwoSteps
  alias Blackboex.TwoSteps.{Codes, Device}

  test "makes the codes of the standard" do
    # RFC 6238, appendix B, with 6 digits
    for {at, code} <- [
          {59, "287082"},
          {1_111_111_109, "081804"},
          {1_234_567_890, "005924"},
          {20_000_000_000, "353130"}
        ],
        do: assert(Codes.code("12345678901234567890", DateTime.from_unix!(at)) == code)
  end

  describe "one person" do
    test "turns it on with a code of the app" do
      user = user_fixture(%{email: "ana+1@example.com"})
      refute TwoSteps.on?(user)
      assert TwoSteps.status(user) == nil

      %{secret: secret, uri: uri, text: text} = TwoSteps.prepare(user)

      assert uri ==
               "otpauth://totp/Blackboex:ana%2B1%40example.com?secret=#{text}&issuer=Blackboex"

      assert {:error, :wrong_code} = TwoSteps.turn_on(user, secret, "000 000")
      refute TwoSteps.on?(user)

      <<a::binary-3, b::binary-3>> = Codes.code(secret)
      assert {:ok, codes} = TwoSteps.turn_on(user, secret, "#{a} #{b}")
      assert length(Enum.uniq(codes)) == 10
      assert %{recovery_codes: 10} = TwoSteps.status(user)

      # Nobody can read them in the database
      refute inspect(Repo.query!("SELECT * FROM login_devices").rows) =~ hd(codes)

      other = TwoSteps.prepare(user).secret
      assert {:error, :already_on} = TwoSteps.turn_on(user, other, Codes.code(other))
      assert Repo.get!(Device, user.id).secret == secret
    end

    test "each code works once" do
      %{user: user, recovery_codes: [first | _]} = two_steps_fixture()
      used = Codes.code(Repo.get!(Device, user.id).secret)
      assert {:error, :wrong_code} = TwoSteps.check(user, used)

      code = app_code(user)
      assert {:ok, :app} = TwoSteps.check(user, code)
      assert {:error, :wrong_code} = TwoSteps.check(user, code)

      assert {:ok, {:recovery, 9}} = TwoSteps.check(user, " #{String.upcase(first)} ")
      assert {:error, :wrong_code} = TwoSteps.check(user, first)
      assert {:error, :wrong_code} = TwoSteps.check(user, "")
      assert {:error, :wrong_code} = TwoSteps.check(user_fixture(), "123456")
    end

    test "waits after many wrong codes" do
      %{user: user} = two_steps_fixture()
      for _ <- 1..5, do: assert({:error, :wrong_code} = TwoSteps.check(user, "000000"))
      assert {:error, :too_many} = TwoSteps.check(user, app_code(user))

      ago = DateTime.add(DateTime.utc_now(), -16, :minute)
      Device |> Repo.get!(user.id) |> Ecto.Changeset.change(failed_at: ago) |> Repo.update!()
      assert {:error, :wrong_code} = TwoSteps.check(user, "000000")
      assert {:ok, :app} = TwoSteps.check(user, app_code(user))
    end

    test "changes the recovery codes, and turns it off, with a code" do
      %{user: user, recovery_codes: [old, other | _]} = two_steps_fixture()
      assert {:error, :wrong_code} = TwoSteps.new_recovery_codes(user, "000000")
      assert {:ok, [new | _]} = TwoSteps.new_recovery_codes(user, old)
      assert {:error, :wrong_code} = TwoSteps.turn_off(user, other)
      assert :ok = TwoSteps.turn_off(user, new)
      refute TwoSteps.on?(user)
    end
  end

  describe "an organization" do
    setup do
      %{user: owner, recovery_codes: _codes} = two_steps_fixture()
      org = org_fixture(%{user: owner})
      member = user_fixture()
      org_member_fixture(%{org: org, user: member, role: :admin})
      %{owner: owner, org: org, member: member}
    end

    test "requires it, and who does not have it cannot enter its projects", ctx do
      %{owner: owner, org: org, member: member} = ctx
      project = Projects.get_default_project(org.id)
      assert Projects.can_enter?(member, project)
      assert {:error, :turn_on_first} = TwoSteps.set_required(org, member, true)

      assert {:ok, org} = TwoSteps.set_required(org, owner, true)
      assert TwoSteps.allowed?(org, owner)
      refute TwoSteps.allowed?(org, member)
      refute Projects.can_enter?(member, project)
      assert TwoSteps.required_by(member) == [org.name]
      assert TwoSteps.members_on(org) == MapSet.new([owner.id])
      assert "two_steps.required" in Enum.map(Audit.list(org.id), & &1.action)

      two_steps_fixture(%{user: member})
      assert Projects.can_enter?(member, project)

      {:ok, org} = TwoSteps.set_required(org, owner, false)
      assert TwoSteps.allowed?(org, user_fixture())
    end

    test "an owner turns it off for who lost the phone", %{owner: owner, org: org} = ctx do
      two_steps_fixture(%{user: ctx.member})
      assert :ok = TwoSteps.turn_off_for(org, owner, ctx.member)
      refute TwoSteps.on?(ctx.member)
      assert_received {:email, %{subject: "Your login in two steps is off", to: [{_, to}]}}
      assert to == ctx.member.email

      assert %{user_id: user_id, name: name} =
               Enum.find(Audit.list(org.id), &(&1.action == "two_steps.off_by_owner"))

      assert {user_id, name} == {owner.id, ctx.member.email}
    end

    # Who invites a person to an organization must not get the way to the other ones
    test "nobody turns it off for a person of an organization of others", ctx do
      %{owner: owner, org: org, member: member} = ctx
      two_steps_fixture(%{user: member})
      refute TwoSteps.can_turn_off_for?(member, owner)
      refute TwoSteps.can_turn_off_for?(owner, owner)
      refute TwoSteps.can_turn_off_for?(owner, user_fixture())

      # Of the person, but shared
      theirs = org_fixture(%{user: member})
      assert TwoSteps.can_turn_off_for?(owner, member)
      other = org_member_fixture(%{org: theirs})
      assert {:error, :not_allowed} = TwoSteps.turn_off_for(org, owner, member)
      assert TwoSteps.on?(member)

      Repo.delete!(other)
      assert TwoSteps.can_turn_off_for?(owner, member)
      admin = %{user_fixture() | is_platform_admin: true}
      assert TwoSteps.can_turn_off_for?(admin, member)
    end
  end
end
