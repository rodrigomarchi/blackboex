defmodule Blackboex.Tenancy.UserFkOnDeleteTest do
  @moduledoc """
  Locks the tenancy invariant (plano §5.3): deleting a user that still owns a
  unified `agent_runs` row must be BLOCKED by a foreign-key constraint
  (`ON DELETE NO ACTION` / RESTRICT), surfacing as a `foreign_key_violation` —
  never as a `not_null_violation` produced by an incompatible
  `on_delete: :nilify_all` + `null: false` pairing.

  The test deletes a dedicated `actor` user whose ONLY referencing row is the
  run, so the violation is unambiguously the run's FK (not some other table that
  references the org owner).
  """
  use Blackboex.DataCase, async: true

  alias Blackboex.Repo

  describe "agent_runs.user_id on_delete (unified model)" do
    setup [:create_user_and_org]

    test "deleting a user with agent runs is blocked by the agent_runs FK",
         %{user: owner, org: org} do
      api = api_fixture(%{user: owner, org: org})
      actor = user_fixture()

      _run = agent_run_fixture(%{api: api, user: actor})

      assert %Ecto.ConstraintError{type: :foreign_key, constraint: "agent_runs_user_id_fkey"} =
               delete_and_capture(actor)
    end
  end

  # Repo.delete/1 on a bare struct has no changeset constraint mapping, so a DB
  # constraint violation propagates as a raised Postgrex.Error rather than an
  # {:error, changeset}. Capture and return it for assertion.
  defp delete_and_capture(user) do
    Repo.delete(user)
    flunk("expected Repo.delete/1 to raise on the user FK")
  rescue
    error -> error
  end
end
