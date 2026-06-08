defmodule Blackboex.Repo.Migrations.DropApiConversationTables do
  use Ecto.Migration

  # The API family is migrated onto the unified agent_conversations/agent_runs/
  # agent_events model (Blackboex.AgentConversations + the Blackboex.Agents
  # runtime). This was the last family — the bespoke conversations/runs/events
  # tables are now dead and dropped. The only external FK into them is
  # `api_edit_proposals.run_id`, re-pointed here to `agent_runs`. Pre-launch, no
  # data to preserve. Forward-only: the squash at the end of the migration project
  # regenerates the baseline.

  def up do
    # Re-point the edit-proposal run FK from the dropped `runs` table to `agent_runs`.
    drop constraint(:api_edit_proposals, "api_edit_proposals_run_id_fkey")

    alter table(:api_edit_proposals) do
      modify :run_id, references(:agent_runs, type: :binary_id, on_delete: :delete_all),
        null: false
    end

    drop table(:events)
    drop table(:runs)
    drop table(:conversations)
  end

  def down do
    raise Ecto.MigrationError,
      message:
        "irreversible: api conversations/runs/events tables were dropped during the agent unification"
  end
end
