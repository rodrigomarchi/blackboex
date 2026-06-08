defmodule Blackboex.Repo.Migrations.DropPageConversationTables do
  use Ecto.Migration

  # The Page family is migrated onto the unified agent_conversations/agent_runs/
  # agent_events model (Blackboex.AgentConversations + the Blackboex.Agents
  # runtime). Its bespoke per-family tables are now dead and dropped. Pre-launch,
  # no data to preserve. Forward-only: the squash at the end of the migration
  # project will regenerate the baseline.

  def up do
    drop table(:page_events)
    drop table(:page_runs)
    drop table(:page_conversations)
  end

  def down do
    raise Ecto.MigrationError,
      message:
        "irreversible: page_* conversation tables were dropped during the agent unification"
  end
end
