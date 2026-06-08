defmodule Blackboex.Repo.Migrations.CreateProjectEnvVars do
  use Ecto.Migration

  # Created originally as :flow_secrets, then renamed to :project_env_vars.
  # PostgreSQL preserves identifier names across a table rename, so the PK/FK/
  # project_id-index names remain `flow_secrets_*` while the kind column + its
  # constraint/indexes (added after the rename) carry `project_env_vars_*` names.
  def change do
    create table(:flow_secrets, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :organization_id,
          references(:organizations, type: :binary_id, on_delete: :delete_all),
          null: false

      add :name, :string, null: false
      add :encrypted_value, :binary, null: false

      add :project_id, references(:projects, type: :binary_id, on_delete: :delete_all),
        null: false

      timestamps()
    end

    create index(:flow_secrets, [:project_id])

    rename table(:flow_secrets), to: table(:project_env_vars)

    alter table(:project_env_vars) do
      add :kind, :string, null: false, default: "env"
    end

    create constraint(:project_env_vars, :kind_must_be_valid,
             check: "kind IN ('env', 'llm_anthropic')"
           )

    create unique_index(:project_env_vars, [:project_id, :kind, :name])

    create unique_index(:project_env_vars, [:project_id, :kind],
             where: "kind = 'llm_anthropic'",
             name: :project_env_vars_unique_llm_per_project_idx
           )

    create index(:project_env_vars, [:organization_id])
  end
end
