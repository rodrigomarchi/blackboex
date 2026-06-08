defmodule Blackboex.Repo.Migrations.CreateAgentEvents do
  use Ecto.Migration

  def change do
    create table(:agent_events, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :run_id, references(:agent_runs, type: :binary_id, on_delete: :delete_all), null: false

      add :conversation_id,
          references(:agent_conversations, type: :binary_id, on_delete: :delete_all),
          null: false

      add :sequence, :integer, null: false
      add :event_type, :string, null: false
      add :role, :string
      add :content, :text
      add :tool_name, :string
      add :tool_input, :map
      add :tool_output, :map
      add :tool_success, :boolean
      add :tool_duration_ms, :integer
      add :code_snapshot, :text
      add :test_snapshot, :text
      add :input_tokens, :integer
      add :output_tokens, :integer
      add :cost_cents, :integer
      add :metadata, :map, null: false, default: %{}
      # Immutable events: explicit inserted_at only, no updated_at.
      add :inserted_at, :utc_datetime_usec, null: false, default: fragment("now()")
    end

    create constraint(:agent_events, :agent_events_event_type_check,
             check: """
             event_type IN (
               'user_message','system_message','assistant_message',
               'tool_call','tool_result','code_snapshot','guardrail_trigger','error','status_change',
               'plan_drafted','plan_approved','task_dispatched','task_completed','task_failed',
               'completed','failed','canceled',
               'content_delta','definition_delta','code_delta'
             )
             """
           )

    create constraint(:agent_events, :agent_events_role_check,
             check: "role IN ('user','assistant','system','tool')"
           )

    create unique_index(:agent_events, [:run_id, :sequence], name: :agent_events_run_sequence_idx)

    create index(:agent_events, [:conversation_id, :inserted_at])
    create index(:agent_events, [:tool_name], where: "tool_name IS NOT NULL")
  end
end
