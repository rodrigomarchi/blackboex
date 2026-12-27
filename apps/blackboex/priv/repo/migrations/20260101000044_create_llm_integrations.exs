defmodule Blackboex.Repo.Migrations.CreateLlmIntegrations do
  use Ecto.Migration

  def change do
    create table(:llm_integrations, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :organization_id, references(:organizations, type: :binary_id, on_delete: :delete_all),
        null: false

      add :project_id, references(:projects, type: :binary_id, on_delete: :delete_all),
        null: false

      add :name, :string, null: false
      add :provider, :string, null: false
      add :model, :string, null: false
      add :base_url, :text
      add :credentials, :binary
      add :options, :binary
      add :active, :boolean, null: false, default: false

      timestamps()
    end

    create index(:llm_integrations, [:organization_id])
    create unique_index(:llm_integrations, [:project_id, :name])

    create unique_index(:llm_integrations, [:project_id],
             where: "active",
             name: :llm_integrations_one_active_per_project_index
           )

    execute "DELETE FROM project_env_vars WHERE kind <> 'env'", ""

    drop unique_index(:project_env_vars, [:project_id, :kind],
           where: "kind = 'llm_anthropic'",
           name: :project_env_vars_unique_llm_per_project_idx
         )

    drop unique_index(:project_env_vars, [:project_id, :kind, :name])

    drop constraint(:project_env_vars, :kind_must_be_valid,
           check: "kind IN ('env', 'llm_anthropic')"
         )

    alter table(:project_env_vars) do
      remove :kind, :string, null: false, default: "env"
    end

    create unique_index(:project_env_vars, [:project_id, :name])
  end
end
