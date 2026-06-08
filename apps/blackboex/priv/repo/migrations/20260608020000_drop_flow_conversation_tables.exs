defmodule Blackboex.Repo.Migrations.DropFlowConversationTables do
  use Ecto.Migration

  # The Flow family is migrated onto the unified agent_conversations/agent_runs/
  # agent_events model (Blackboex.AgentConversations + the Blackboex.Agents
  # runtime). Its bespoke per-family tables are now dead and dropped. Pre-launch,
  # no data to preserve. Forward-only: the squash at the end of the migration
  # project will regenerate the baseline.

  def up do
    drop table(:flow_events)
    drop table(:flow_runs)
    drop table(:flow_conversations)
  end

  def down do
    raise Ecto.MigrationError,
      message:
        "irreversible: flow_* conversation tables were dropped during the agent unification"
  end
end
