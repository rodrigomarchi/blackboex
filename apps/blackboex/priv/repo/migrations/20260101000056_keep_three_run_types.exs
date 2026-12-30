defmodule Blackboex.Repo.Migrations.KeepThreeRunTypes do
  use Ecto.Migration

  def up do
    drop constraint(:agent_runs, :agent_runs_run_type_check)
    execute "UPDATE agent_runs SET run_type = 'generate' WHERE run_type = 'generation'"

    execute "UPDATE agent_runs SET run_type = 'edit' WHERE run_type NOT IN ('generate', 'edit', 'plan')"

    create constraint(:agent_runs, :agent_runs_run_type_check,
             check: "run_type IN ('generate', 'edit', 'plan')"
           )
  end
end
