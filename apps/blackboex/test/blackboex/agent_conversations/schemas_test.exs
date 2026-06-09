defmodule Blackboex.AgentConversations.SchemasTest do
  @moduledoc """
  Pure changeset tests for the unified `agent_*` schemas (no DB inserts — those
  DB-level invariants are covered by `Blackboex.AgentConversations.MigrationTest`
  and the facade/fixtures slice). Validates the Ecto layer: required fields,
  `Ecto.Enum` casting of the superset value lists, and that the DB-generated
  `subject_id` is never cast.
  """
  use Blackboex.DataCase, async: true

  alias Blackboex.AgentConversations.AgentConversation
  alias Blackboex.AgentConversations.AgentEvent
  alias Blackboex.AgentConversations.AgentRun

  defp uuid, do: Ecto.UUID.generate()

  describe "AgentConversation.changeset/2" do
    test "is valid with the required fields" do
      cs =
        AgentConversation.changeset(%AgentConversation{}, %{
          subject_type: "api",
          organization_id: uuid(),
          project_id: uuid(),
          api_id: uuid()
        })

      assert cs.valid?
    end

    test "requires subject_type, organization_id, project_id" do
      cs = AgentConversation.changeset(%AgentConversation{}, %{})

      errors = errors_on(cs)
      assert errors[:subject_type]
      assert errors[:organization_id]
      assert errors[:project_id]
    end

    test "rejects a subject_type outside the enum" do
      cs =
        AgentConversation.changeset(%AgentConversation{}, %{
          subject_type: "bogus",
          organization_id: uuid(),
          project_id: uuid()
        })

      refute cs.valid?
      assert errors_on(cs)[:subject_type]
    end

    test "never casts the DB-generated subject_id" do
      cs =
        AgentConversation.changeset(%AgentConversation{}, %{
          subject_type: "api",
          organization_id: uuid(),
          project_id: uuid(),
          api_id: uuid(),
          subject_id: uuid()
        })

      refute Map.has_key?(cs.changes, :subject_id)
    end

    test "exposes the artifact subject_type and status enums" do
      assert AgentConversation.subject_types() == [:api, :flow, :page, :playground]
      assert AgentConversation.statuses() == [:active, :archived]
    end
  end

  describe "AgentRun.changeset/2" do
    defp run_attrs(extra \\ %{}) do
      Map.merge(
        %{
          conversation_id: uuid(),
          subject_type: "api",
          subject_id: uuid(),
          organization_id: uuid(),
          project_id: uuid(),
          user_id: 1,
          run_type: "generation"
        },
        extra
      )
    end

    test "is valid with the required fields" do
      assert AgentRun.changeset(%AgentRun{}, run_attrs()).valid?
    end

    test "requires the core fields" do
      errors = errors_on(AgentRun.changeset(%AgentRun{}, %{}))
      assert errors[:conversation_id]
      assert errors[:subject_type]
      assert errors[:subject_id]
      assert errors[:run_type]
      assert errors[:user_id]
    end

    test "rejects a run_type outside the enum" do
      cs = AgentRun.changeset(%AgentRun{}, run_attrs(%{run_type: "bogus"}))
      refute cs.valid?
      assert errors_on(cs)[:run_type]
    end

    test "rejects project as a subject_type" do
      cs = AgentRun.changeset(%AgentRun{}, run_attrs(%{subject_type: "project"}))
      refute cs.valid?
      assert errors_on(cs)[:subject_type]
    end

    test "accepts every run_type in the superset" do
      for rt <- ~w(generation edit test_only doc_only generate plan execute) do
        assert AgentRun.changeset(%AgentRun{}, run_attrs(%{run_type: rt})).valid?,
               "expected run_type #{rt} to be valid"
      end
    end

    test "rejects a status outside the enum (completion changeset)" do
      cs = AgentRun.completion_changeset(%AgentRun{}, %{status: "bogus"})
      refute cs.valid?
      assert errors_on(cs)[:status]
    end
  end

  describe "AgentEvent.changeset/2" do
    defp event_attrs(extra \\ %{}) do
      Map.merge(
        %{run_id: uuid(), conversation_id: uuid(), sequence: 0, event_type: "user_message"},
        extra
      )
    end

    test "is valid with the required fields" do
      assert AgentEvent.changeset(%AgentEvent{}, event_attrs()).valid?
    end

    test "requires run_id, conversation_id, sequence, event_type" do
      errors = errors_on(AgentEvent.changeset(%AgentEvent{}, %{}))
      assert errors[:run_id]
      assert errors[:conversation_id]
      assert errors[:sequence]
      assert errors[:event_type]
    end

    test "rejects an event_type outside the superset" do
      cs = AgentEvent.changeset(%AgentEvent{}, event_attrs(%{event_type: "bogus"}))
      refute cs.valid?
      assert errors_on(cs)[:event_type]
    end

    test "accepts the cross-family event_type superset" do
      for et <-
            ~w(tool_call code_snapshot plan_drafted content_delta definition_delta code_delta canceled) do
        assert AgentEvent.changeset(%AgentEvent{}, event_attrs(%{event_type: et})).valid?,
               "expected event_type #{et} to be valid"
      end
    end

    test "rejects a role outside the enum but allows nil" do
      bad = AgentEvent.changeset(%AgentEvent{}, event_attrs(%{role: "wizard"}))
      refute bad.valid?
      assert errors_on(bad)[:role]

      assert AgentEvent.changeset(%AgentEvent{}, event_attrs(%{role: "assistant"})).valid?
      assert AgentEvent.changeset(%AgentEvent{}, event_attrs(%{})).valid?
    end
  end
end
