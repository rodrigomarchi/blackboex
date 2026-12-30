defmodule Blackboex.Repo.Migrations.CreateNodeStepsAndApprovals do
  use Ecto.Migration

  def change do
    alter table(:node_executions) do
      add :waits_on, {:array, :binary_id}, null: false, default: []
    end

    create table(:node_steps, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :node_execution_id,
          references(:node_executions, type: :binary_id, on_delete: :delete_all),
          null: false

      add :position, :integer, null: false
      add :kind, :string, null: false
      add :status, :string, null: false
      add :text, :text
      add :message, :binary
      add :call_id, :string
      add :name, :string
      add :target_type, :string
      add :target_id, :binary_id
      add :needs_approval, :boolean, null: false, default: false
      add :arguments, :map
      add :result, :map
      add :error, :text
      add :input_tokens, :integer
      add :output_tokens, :integer
      add :cost_cents, :integer
      add :duration_ms, :integer

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:node_steps, [:node_execution_id, :position])

    create table(:approvals, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :organization_id,
          references(:organizations, type: :binary_id, on_delete: :delete_all),
          null: false

      add :project_id, references(:projects, type: :binary_id, on_delete: :delete_all),
        null: false

      add :flow_execution_id,
          references(:flow_executions, type: :binary_id, on_delete: :delete_all),
          null: false

      add :node_execution_id,
          references(:node_executions, type: :binary_id, on_delete: :delete_all),
          null: false

      add :node_step_id, references(:node_steps, type: :binary_id, on_delete: :delete_all)
      add :title, :string, null: false
      add :message, :text
      add :payload, :map
      add :status, :string, null: false, default: "pending"
      add :note, :text
      add :decided_by_id, references(:users, on_delete: :nilify_all)
      add :decided_at, :utc_datetime_usec
      add :expires_at, :utc_datetime_usec

      timestamps(type: :utc_datetime_usec)
    end

    # A node asks once, and once for each step
    create unique_index(:approvals, [:node_execution_id, :node_step_id], nulls_distinct: false)
    create index(:approvals, [:project_id, :status, :inserted_at])
    create index(:approvals, [:flow_execution_id])
    create index(:approvals, [:organization_id])
    create index(:approvals, [:node_step_id])
    create index(:approvals, [:decided_by_id])
    create index(:approvals, [:expires_at], where: "status = 'pending'")
  end
end
