defmodule Blackboex.Tenancy.EnumCheckConstraintsTest do
  @moduledoc """
  Locks the DB-level CHECK constraints (plano §2.4 / §1.4.3) that back the
  "stringly-typed enum" fields. The Ecto changeset already enforces the allowed
  values via `validate_inclusion/3`, but a raw write (admin panel, `bin/blackboex
  eval`, `Repo.insert_all`) bypasses that — the CHECK is the DB backstop.

  Each test starts from a valid fixture and bypasses `validate_inclusion` with
  `Ecto.Changeset.change/2` (no validations) so the write reaches the DB and the
  CHECK is the thing under test.
  """
  use Blackboex.DataCase, async: true

  import Ecto.Changeset, only: [change: 2]

  alias Blackboex.Repo

  describe "apis enum CHECK constraints" do
    setup [:create_user_and_org]

    setup %{user: user, org: org} do
      %{api: api_fixture(%{user: user, org: org})}
    end

    test "rejects an invalid status", %{api: api} do
      assert %Ecto.ConstraintError{type: :check, constraint: "apis_status_check"} =
               capture_constraint(fn -> Repo.update(change(api, status: "garbage")) end)
    end

    test "rejects an invalid method", %{api: api} do
      assert %Ecto.ConstraintError{type: :check, constraint: "apis_method_check"} =
               capture_constraint(fn -> Repo.update(change(api, method: "TRACE")) end)
    end

    test "rejects an invalid template_type", %{api: api} do
      assert %Ecto.ConstraintError{type: :check, constraint: "apis_template_type_check"} =
               capture_constraint(fn -> Repo.update(change(api, template_type: "nonsense")) end)
    end

    test "rejects an invalid visibility", %{api: api} do
      assert %Ecto.ConstraintError{type: :check, constraint: "apis_visibility_check"} =
               capture_constraint(fn -> Repo.update(change(api, visibility: "secret")) end)
    end

    test "accepts every documented valid value", %{api: api} do
      assert {:ok, _} = Repo.update(change(api, status: "published"))
      assert {:ok, _} = Repo.update(change(api, method: "DELETE"))
      assert {:ok, _} = Repo.update(change(api, template_type: "crud"))
      assert {:ok, _} = Repo.update(change(api, visibility: "public"))
    end
  end

  describe "flows enum CHECK constraints" do
    test "rejects an invalid status" do
      flow = flow_fixture()

      assert %Ecto.ConstraintError{type: :check, constraint: "flows_status_check"} =
               capture_constraint(fn -> Repo.update(change(flow, status: "garbage")) end)
    end

    test "accepts every documented valid value" do
      flow = flow_fixture()
      assert {:ok, _} = Repo.update(change(flow, status: "active"))
      assert {:ok, _} = Repo.update(change(flow, status: "archived"))
    end
  end

  describe "pages enum CHECK constraints" do
    test "rejects an invalid status" do
      page = page_fixture()

      assert %Ecto.ConstraintError{type: :check, constraint: "pages_status_check"} =
               capture_constraint(fn -> Repo.update(change(page, status: "garbage")) end)
    end
  end

  describe "plans enum CHECK constraints" do
    test "rejects an invalid status" do
      plan = plan_fixture()

      assert %Ecto.ConstraintError{type: :check, constraint: "plans_status_check"} =
               capture_constraint(fn -> Repo.update(change(plan, status: "garbage")) end)
    end
  end

  describe "plan_tasks enum CHECK constraints" do
    test "rejects an invalid status" do
      task = plan_task_fixture()

      assert %Ecto.ConstraintError{type: :check, constraint: "plan_tasks_status_check"} =
               capture_constraint(fn -> Repo.update(change(task, status: "garbage")) end)
    end

    test "rejects an invalid artifact_type" do
      task = plan_task_fixture()

      assert %Ecto.ConstraintError{type: :check, constraint: "plan_tasks_artifact_type_check"} =
               capture_constraint(fn -> Repo.update(change(task, artifact_type: "garbage")) end)
    end

    test "rejects an invalid action" do
      task = plan_task_fixture()

      assert %Ecto.ConstraintError{type: :check, constraint: "plan_tasks_action_check"} =
               capture_constraint(fn -> Repo.update(change(task, action: "garbage")) end)
    end
  end

  # Repo.update/1 on a `change/2` changeset has no declared constraint mapping, so
  # a CHECK violation propagates as a raised Postgrex.Error rather than an
  # {:error, changeset}. Capture and return it for assertion.
  defp capture_constraint(fun) do
    fun.()
    flunk("expected a DB CHECK violation")
  rescue
    error -> error
  end
end
