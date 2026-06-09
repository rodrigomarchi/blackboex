defmodule Blackboex.AgentConversations.MigrationTest do
  @moduledoc """
  DB-level characterization of the Fase 2 unified conversation tables, exercised
  via raw SQL (the Ecto schemas land in a later slice). Locks the risky parts of
  the §2.1 migration before anything depends on them:

    * the STORED generated `subject_id` (COALESCE of the subject FKs),
    * the `subject_match` CHECK (exactly one subject, coherent with subject_type),
    * the "one active conversation per subject" partial unique index,
    * the `(run_id, sequence)` unique index on agent_events.

  FK scaffolding (org/project/api/user) uses the normal fixtures; only the rows
  under test are inserted by raw SQL, since these schemaless tables have no
  fixtures yet and the DB behavior itself is what's being verified.
  """
  use Blackboex.DataCase, async: true

  alias Blackboex.Repo

  setup [:create_user_and_org]

  describe "agent_conversations.subject_id generated column" do
    test "is generated as the api_id for an api conversation", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})

      assert {:ok, %{rows: [[_id, subject_id, "active"]]}} =
               insert_conversation(org.id, api.project_id, "api", {"api_id", api.id})

      assert load(subject_id) == api.id
    end
  end

  describe "agent_conversations subject_match CHECK" do
    test "rejects an api conversation without an api_id", %{user: user, org: org} do
      project = project_fixture(%{user: user, org: org})

      assert {:error,
              %Postgrex.Error{postgres: %{constraint: "agent_conversations_subject_match"}}} =
               insert_conversation(org.id, project.id, "api", nil)
    end

    test "rejects a project conversation", %{user: user, org: org} do
      project = project_fixture(%{user: user, org: org})

      assert {:error,
              %Postgrex.Error{postgres: %{constraint: "agent_conversations_subject_match"}}} =
               insert_conversation(org.id, project.id, "project", nil)
    end
  end

  describe "one active conversation per subject (partial unique index)" do
    test "rejects a second active conversation for the same subject", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})

      assert {:ok, _} = insert_conversation(org.id, api.project_id, "api", {"api_id", api.id})

      assert {:error,
              %Postgrex.Error{postgres: %{constraint: "agent_conversations_unique_active"}}} =
               insert_conversation(org.id, api.project_id, "api", {"api_id", api.id})
    end

    test "allows a fresh active conversation once the previous one is archived",
         %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})

      assert {:ok, %{rows: [[first_id, _, _]]}} =
               insert_conversation(org.id, api.project_id, "api", {"api_id", api.id})

      assert {:ok, _} =
               Repo.query(
                 "UPDATE agent_conversations SET status = 'archived', archived_at = now() WHERE id = $1",
                 [first_id]
               )

      assert {:ok, _} = insert_conversation(org.id, api.project_id, "api", {"api_id", api.id})
    end
  end

  describe "agent_events (run_id, sequence) unique index" do
    test "rejects a duplicate sequence within the same run", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})

      {:ok, %{rows: [[conv_id, subject_id, _]]}} =
        insert_conversation(org.id, api.project_id, "api", {"api_id", api.id})

      {:ok, %{rows: [[run_id]]}} =
        insert_run(conv_id, dump(org.id), dump(api.project_id), subject_id, user.id)

      assert {:ok, _} = insert_event(run_id, conv_id, 0)

      assert {:error, %Postgrex.Error{postgres: %{constraint: "agent_events_run_sequence_idx"}}} =
               insert_event(run_id, conv_id, 0)
    end
  end

  describe "agent_runs / agent_events enum CHECK constraints" do
    test "agent_runs rejects an invalid run_type", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})

      {:ok, %{rows: [[conv_id, subject_id, _]]}} =
        insert_conversation(org.id, api.project_id, "api", {"api_id", api.id})

      assert {:error, %Postgrex.Error{postgres: %{constraint: "agent_runs_run_type_check"}}} =
               insert_run(
                 conv_id,
                 dump(org.id),
                 dump(api.project_id),
                 subject_id,
                 user.id,
                 "bogus"
               )
    end

    test "agent_runs rejects project subject_type", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})

      {:ok, %{rows: [[conv_id, subject_id, _]]}} =
        insert_conversation(org.id, api.project_id, "api", {"api_id", api.id})

      assert {:error, %Postgrex.Error{postgres: %{constraint: "agent_runs_subject_type_check"}}} =
               insert_run(
                 conv_id,
                 dump(org.id),
                 dump(api.project_id),
                 subject_id,
                 user.id,
                 "generation",
                 "project"
               )
    end

    test "agent_events rejects an invalid event_type", %{user: user, org: org} do
      {conv_id, run_id} = conversation_and_run(user, org)

      assert {:error, %Postgrex.Error{postgres: %{constraint: "agent_events_event_type_check"}}} =
               insert_event(run_id, conv_id, 0, "bogus")
    end

    test "agent_events rejects an invalid role", %{user: user, org: org} do
      {conv_id, run_id} = conversation_and_run(user, org)

      assert {:error, %Postgrex.Error{postgres: %{constraint: "agent_events_role_check"}}} =
               insert_event(run_id, conv_id, 0, "user_message", "wizard")
    end
  end

  # ── raw-SQL helpers ──────────────────────────────────────────────

  defp conversation_and_run(user, org) do
    api = api_fixture(%{user: user, org: org})

    {:ok, %{rows: [[conv_id, subject_id, _]]}} =
      insert_conversation(org.id, api.project_id, "api", {"api_id", api.id})

    {:ok, %{rows: [[run_id]]}} =
      insert_run(conv_id, dump(org.id), dump(api.project_id), subject_id, user.id)

    {conv_id, run_id}
  end

  defp dump(uuid_string), do: Ecto.UUID.dump!(uuid_string)
  defp load(uuid_binary), do: Ecto.UUID.load!(uuid_binary)

  # subject_fk: {column_name, uuid_string} | nil
  defp insert_conversation(org_id, project_id, subject_type, subject_fk) do
    {extra_col, extra_ph, extra_val} =
      case subject_fk do
        nil -> {"", "", []}
        {col, val} -> {", #{col}", ", $5", [dump(val)]}
      end

    sql = """
    INSERT INTO agent_conversations
      (id, subject_type, organization_id, project_id#{extra_col}, inserted_at, updated_at)
    VALUES ($1, $2, $3, $4#{extra_ph}, now(), now())
    RETURNING id, subject_id, status
    """

    params =
      [dump(Ecto.UUID.generate()), subject_type, dump(org_id), dump(project_id)] ++ extra_val

    Repo.query(sql, params)
  end

  defp insert_run(
         conv_id,
         org_bin,
         project_bin,
         subject_id_bin,
         user_id,
         run_type \\ "generation",
         subject_type \\ "api"
       ) do
    sql = """
    INSERT INTO agent_runs
      (id, conversation_id, subject_type, subject_id, organization_id, project_id, user_id,
       run_type, inserted_at, updated_at)
    VALUES ($1, $2, $8, $3, $4, $5, $6, $7, now(), now())
    RETURNING id
    """

    Repo.query(sql, [
      dump(Ecto.UUID.generate()),
      conv_id,
      subject_id_bin,
      org_bin,
      project_bin,
      user_id,
      run_type,
      subject_type
    ])
  end

  defp insert_event(run_id_bin, conv_id_bin, sequence, event_type \\ "user_message", role \\ nil) do
    sql = """
    INSERT INTO agent_events (id, run_id, conversation_id, sequence, event_type, role)
    VALUES ($1, $2, $3, $4, $5, $6)
    RETURNING id
    """

    Repo.query(sql, [
      dump(Ecto.UUID.generate()),
      run_id_bin,
      conv_id_bin,
      sequence,
      event_type,
      role
    ])
  end
end
