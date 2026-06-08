defmodule Blackboex.Repo.Migrations.DropPlaygroundConversationTables do
  use Ecto.Migration

  # The Playground family is migrated onto the unified agent_conversations/
  # agent_runs/agent_events model (Blackboex.AgentConversations + the
  # Blackboex.Agents runtime). Its bespoke per-family tables are now dead and
  # dropped. Pre-launch, no data to preserve. Forward-only: the squash at the end
  # of the migration project will regenerate the baseline.

  def up do
    drop table(:playground_events)
    drop table(:playground_runs)
    drop table(:playground_conversations)
  end

  def down do
    raise Ecto.MigrationError,
      message:
        "irreversible: playground_* conversation tables were dropped during the agent unification"
  end
end
