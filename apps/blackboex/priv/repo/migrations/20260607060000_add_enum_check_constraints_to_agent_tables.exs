defmodule Blackboex.Repo.Migrations.AddEnumCheckConstraintsToAgentTables do
  use Ecto.Migration

  # DB CHECK backstops for the agent_* enum fields not already covered by the
  # create migration (which shipped subject_match + the two status CHECKs).
  # Values mirror the Ecto.Enum lists on AgentRun/AgentEvent exactly.
  #
  # `subject_type` needs no separate CHECK: agent_conversations_subject_match
  # already rejects any value outside api/flow/page/playground/project.
  # `col IN (...)` lets NULL through, which is correct for the nullable `role`.

  def up do
    create constraint(:agent_runs, :agent_runs_run_type_check,
             check:
               "run_type IN ('generation','edit','test_only','doc_only','generate','plan','execute')"
           )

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
  end

  def down do
    drop constraint(:agent_runs, :agent_runs_run_type_check)
    drop constraint(:agent_events, :agent_events_event_type_check)
    drop constraint(:agent_events, :agent_events_role_check)
  end
end
