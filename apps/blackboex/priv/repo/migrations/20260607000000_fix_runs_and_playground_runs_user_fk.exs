defmodule Blackboex.Repo.Migrations.FixRunsAndPlaygroundRunsUserFk do
  use Ecto.Migration

  # `runs` (API) and `playground_runs` still shipped `user_id` as `null: false`
  # with `on_delete: :nilify_all` — the same latent bug already fixed for
  # `page_runs`/`flow_runs`/`project_runs`. The pairing is contradictory: deleting
  # a user makes Postgres try `UPDATE ... SET user_id = NULL`, which violates the
  # NOT NULL constraint and rolls the delete back with a confusing not-null error.
  #
  # Switch both to `on_delete: :nothing` (NO ACTION / RESTRICT) so a user with
  # live runs is blocked by a clear foreign-key violation on the run's FK. This
  # is the baseline for the agent-unification plan's tenancy invariant; the
  # `agent_runs` table introduced in Fase 2 ships with the correct semantics.

  def up do
    drop constraint(:runs, "runs_user_id_fkey")

    alter table(:runs) do
      modify :user_id, references(:users, on_delete: :nothing), null: false
    end

    drop constraint(:playground_runs, "playground_runs_user_id_fkey")

    alter table(:playground_runs) do
      modify :user_id, references(:users, on_delete: :nothing), null: false
    end
  end

  def down do
    drop constraint(:runs, "runs_user_id_fkey")

    alter table(:runs) do
      modify :user_id, references(:users, on_delete: :nilify_all), null: false
    end

    drop constraint(:playground_runs, "playground_runs_user_id_fkey")

    alter table(:playground_runs) do
      modify :user_id, references(:users, on_delete: :nilify_all), null: false
    end
  end
end
