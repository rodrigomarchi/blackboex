defmodule Blackboex.Repo.Migrations.DropProjectConversationTables do
  use Ecto.Migration

  # The project (meta-orchestrator) family is now migrated onto the unified
  # agent_conversations/agent_runs/agent_events model (Blackboex.AgentConversations,
  # subject_type :project). This was the last family — the bespoke
  # project_conversations/project_runs/project_events tables are now dead and
  # dropped. The only external FK into them is `plans.run_id`, re-pointed here to
  # `agent_runs` (preserving the original nullable / on_delete: :nilify_all
  # semantics). Pre-launch, no data to preserve. Forward-only: the squash at the
  # end of the migration project regenerates the baseline.

  def up do
    # Re-point the plan's run FK from the dropped `project_runs` table to `agent_runs`.
    drop constraint(:plans, "plans_run_id_fkey")

    # Any pre-launch `plans.run_id` still pointing at a (now-dead) project_runs row
    # has no match in agent_runs. The FK is nullable (`on_delete: :nilify_all`), so
    # null the orphans before the new constraint is enforced — no data to preserve.
    execute """
    UPDATE plans
    SET run_id = NULL
    WHERE run_id IS NOT NULL
      AND run_id NOT IN (SELECT id FROM agent_runs)
    """

    alter table(:plans) do
      modify :run_id, references(:agent_runs, type: :binary_id, on_delete: :nilify_all)
    end

    drop table(:project_events)
    drop table(:project_runs)
    drop table(:project_conversations)
  end

  def down do
    raise Ecto.MigrationError,
      message:
        "irreversible: project conversations/runs/events tables were dropped during the agent unification"
  end
end
